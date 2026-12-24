/* buffer.c, Femto Emacs, Hugh Barney, Public Domain, 2016 */

#include <assert.h>
#include <string.h>
#include "header.h"
#include <sys/stat.h>
#include <limits.h>

static long buffer_ids = 0;  /* b_id: a new one for every buffer */

void buffer_init(buffer_t *bp)
{
	bp->b_mark = NOMARK;
	bp->b_point = 0;
	bp->b_paren = NOPAREN;
	bp->b_paren_at = NOPAREN;
	bp->b_cpoint = 0;
	bp->b_page = 0;
	bp->b_epage = 0;
	bp->b_size = 0;
	bp->b_psize = 0;
	bp->b_flags = 0;
	bp->b_read_mode = bp->b_read_visual = bp->b_read_pending = 0;
	bp->b_read_count = 0;
	bp->b_cnt = 0;
	bp->b_buf = NULL;
	bp->b_ebuf = NULL;
	bp->b_gap = NULL;
	bp->b_egap = NULL;
	bp->b_next = NULL;
	bp->b_bname[0] = '\0';
	bp->b_fname[0] = '\0';
	bp->b_id = ++buffer_ids;
	bp->b_narrowed = 0;
	bp->b_narrow_start = bp->b_narrow_tail = 0;
	bp->b_folds = NULL;
	bp->b_shard = NULL;
	bp->b_shard_label[0] = '\0';
	bp->b_line_base = 0;
	bp->b_nfolds = bp->b_capfolds = 0;
	bp->b_changes = bp->b_drawn = 0;
	bp->b_used = 0;            /* never yet the buffer of a key */
	bp->b_disk = 0;            /* its file: not read yet (gap.c) */
	bp->b_backed_up = 0;       /* backup.c */
	bp->b_autosaved = 0;
	bp->b_autosave_warned = 0;
}

void zero_buffer(buffer_t *bp)
{
	/* reset the gap, make it the whole buffer */
	bp->b_gap = bp->b_buf;
	bp->b_egap = bp->b_ebuf;
	bp->b_point = 0; /* goto start of buffer */
	bp->b_mark = NOMARK;
	record_change(bp, 'r', 0, NULL, 0);
}

/* get the size of the document in the buffer */
point_t document_size(buffer_t *bp)
{
	return (bp->b_ebuf - bp->b_buf) - (bp->b_egap - bp->b_gap);
}

int buffer_is_empty(buffer_t *bp)
{
	if (bp->b_gap == bp->b_buf && bp->b_egap == bp->b_ebuf)
		return 1;
	return 0;
}

/*
 * Find a buffer, by buffer name. Return a pointer to the buffer_t
 * structure associated with it. If the buffer is not found and the
 * "cflag" is TRUE, create it.
 */
buffer_t *find_buffer (char *bname, int cflag)
{
	buffer_t *bp = NULL;
	buffer_t *sb = NULL;

	bp = bheadp;
	while (bp != NULL) {
		if (strcmp(bname, bp->b_bname) == 0) {
			return (bp);
		}
		bp = bp->b_next;
	}

	if (cflag != FALSE) {
		if ((bp = (buffer_t *) malloc (sizeof (buffer_t))) == NULL)
			return (0);

		buffer_init(bp);
		assert(bp != NULL);

		/* find the place in the list to insert this buffer */
		if (bheadp == NULL) {
			bheadp = bp;
		} else if (strcmp(bheadp->b_bname, bname) > 0) {
			/* insert at the begining */
			bp->b_next = bheadp;
			bheadp = bp;
		} else {
			for (sb = bheadp; sb->b_next != NULL; sb = sb->b_next)
				if (strcmp (sb->b_next->b_bname, bname) > 0)
					break;

			/* and insert it */
			bp->b_next = sb->b_next;
			sb->b_next = bp;
		}

		safe_strncpy(bp->b_bname, bname, NBUFN);
		if (bp->b_bname[0] == '*')
			add_mode(bp, B_SPECIAL); /* special buffers start with * in the name */
		else if (global_undo_mode)
			add_mode(bp, B_UNDO);

		/* a newly created buffer needs to have a gap otherwise it is not ready for insertion */
		if (!growgap(bp, MIN_GAP_EXPAND))
			msg(f_alloc);
	}
	return bp;
}

/*
 * Given a file name, either find the buffer it uses, or create a new
 * empty buffer to put it in.
 */
/* FN with its folder made real (links, .., the current folder resolved),
 * its last name as written: one spelling for one file, there or not yet */
static int real_name(const char *fn, char *out, size_t n)
{
	char dir[PATH_MAX], real[PATH_MAX];
	const char *slash = strrchr(fn, '/'), *base = slash ? slash + 1 : fn;
	if (slash == fn) snprintf(dir, sizeof dir, "/");
	else if (slash) snprintf(dir, sizeof dir, "%.*s", (int) (slash - fn), fn);
	else snprintf(dir, sizeof dir, ".");
	if (realpath(dir, real) == NULL) return 0;
	return snprintf(out, n, "%s/%s", strcmp(real, "/") ? real : "", base) < (int) n;
}

/*
 * Are A and B one file?  The same name, the same file on disk (device and
 * inode: hard links, symbolic links), or, for a file not on disk yet, the
 * same real name.  Comparing the names alone, C-x C-f with the whole path
 * (as TAB completes it) of a file open by a shorter name made a second
 * buffer of the same file, t.txt0: two texts, and a save of one wrote over
 * the other (tests/sim-editor.sh, seed 7; regression one-buffer-per-file).
 */
int same_file(const char *a, const char *b)      /* command.c too */
{
	struct stat sa, sb;
	char ra[PATH_MAX + NAME_MAX + 2], rb[PATH_MAX + NAME_MAX + 2];
	if (strcmp(a, b) == 0) return 1;
	if (!a[0] || !b[0]) return 0;
	if (stat(a, &sa) == 0 && stat(b, &sb) == 0) return sa.st_dev == sb.st_dev && sa.st_ino == sb.st_ino;
	return real_name(a, ra, sizeof ra) && real_name(b, rb, sizeof rb) && strcmp(ra, rb) == 0;
}

buffer_t *find_buffer_by_fname(char *fname)
{
	buffer_t *bp;
	char	 bname[NBUFN];

	for (bp = bheadp; bp != NULL; bp = bp->b_next)
		if (strcmp(fname, bp->b_fname) == 0)
			return (bp);
	for (bp = bheadp; bp != NULL; bp = bp->b_next)
		if (same_file(fname, bp->b_fname))
			return (bp);

	make_buffer_name(bname, fname);
	make_buffer_name_uniq(bname);
	bp = find_buffer(bname, TRUE);
	return (bp);
}

void add_mode(buffer_t *bp, buffer_flags_t mode)
{
	/* we dont allow undo mode for special buffers */
	if ( mode == B_UNDO && (bp->b_flags & B_SPECIAL))
		return;

	bp->b_flags |= mode;
}

void delete_mode(buffer_t *bp, buffer_flags_t mode)
{
	bp->b_flags &= ~mode;
}

/*
 * Unlink from the list of buffers
 * Free the memory associated with the buffer
 * assumes that buffer has been saved if modified
 */
static buffer_t *other_buffer(buffer_t *not);

int delete_buffer(buffer_t *bp)
{
	buffer_t *sb = NULL;
	window_t *wp;

	/* we must have switched to a different buffer first */
	assert(bp != curbp);

	/*
	 * The other windows that show it show another buffer.  Only the
	 * selected window was moved (C-x k, a script's kill-buffer, C-x C-v):
	 * with the window split, the other kept the freed buffer, and C-x 1
	 * then read it (heap-use-after-free, tests/sim-editor.sh, seed 7;
	 * regression kill-buffer-in-two-windows).
	 */
	for (wp = wheadp; wp != NULL; wp = wp->w_next)
		if (wp->w_bufp == bp) {
			buffer_t *other = other_buffer(bp);
			if (other == bp) return FALSE;  /* no other buffer to show */
			disassociate_b(wp);
			associate_b2w(other, wp);
			wp->w_point = other->b_point;   /* the window's places in its new buffer */
			wp->w_mark = other->b_mark;
			wp->w_page = other->b_page;
			wp->w_update = TRUE;
		}
	for (wp = wheadp; wp != NULL; wp = wp->w_next)   /* a pop-up's window gives back another */
		if (wp->w_hijack == bp) {
			buffer_t *other = other_buffer(bp);
			if (other == bp) return FALSE;
			wp->w_hijack = other;
		}

	/* if buffer is the head buffer */
	if (bp == bheadp) {
		bheadp = bp->b_next;
	} else {
		/* find place where the bp buffer is next */
		for (sb = bheadp; sb->b_next != bp && sb->b_next != NULL; sb = sb->b_next)
			;
		assert(sb->b_next == bp || sb->b_next == NULL);
		sb->b_next = bp->b_next;
	}

	/* now we can delete */
	record_change(bp, 'r', 0, NULL, 0);
	free(bp->b_buf);
	fold_free(bp);
	shard_free(bp);                 /* shard.c: its index and kept texts */
	term_buffer_gone(bp);           /* terminal.c: its shell goes */
	sexp_buffer_gone(bp);           /* sexp.c: its checkpoints */
	free(bp);
	return TRUE;
}

/*
 * Which buffer C-x k shows, as in Emacs: the one used most recently, not
 * the next in the list (which showed *backdoor*, 15 November 2026).  A
 * buffer is used when a key starts or ends in it (main.c), so the buffers
 * a script visits for a moment inside a command do not count.  A buffer
 * that another window shows comes after the others; when no other buffer
 * was used, *scratch*.
 */
static unsigned long used_clock;

void buffer_used(buffer_t *bp)
{
	if (bp != NULL)
		bp->b_used = ++used_clock;
}

static int shown_elsewhere(buffer_t *bp)
{
	window_t *wp;

	for (wp = wheadp; wp != NULL; wp = wp->w_next)
		if (wp != curwp && wp->w_bufp == bp)
			return 1;
	return 0;
}

static buffer_t *other_buffer(buffer_t *not)
{
	buffer_t *bp, *best = NULL;
	int pass;

	for (pass = 0; pass < 2 && best == NULL; pass++)
		for (bp = bheadp; bp != NULL; bp = bp->b_next)
			if (bp != not && bp->b_used > 0 && (pass == 1 || !shown_elsewhere(bp)) &&
			    (best == NULL || bp->b_used > best->b_used))
				best = bp;
	/* none used: *scratch*, as in Emacs (made again if need be) */
	if (best == NULL && strcmp(not->b_bname, str_scratch) != 0)
		best = find_buffer(str_scratch, TRUE);
	if (best == NULL)
		best = not->b_next != NULL ? not->b_next : bheadp;
	return best;
}

/* the window shows another buffer than BP, which is about to go */
void show_other_buffer(buffer_t *bp)
{
	buffer_t *other = other_buffer(bp);

	disassociate_b(curwp);
	curbp = other;
	associate_b2w(curbp, curwp);
}

void next_buffer()
{
	assert(curbp != NULL);
	assert(bheadp != NULL);
	disassociate_b(curwp);
	curbp = (curbp->b_next != NULL ? curbp->b_next : bheadp);
	associate_b2w(curbp,curwp);
}

/* C-x left: the buffer before this one (C-x right, C-x n: the one after) */
void previous_buffer()
{
	buffer_t *bp, *prev = NULL;

	assert(curbp != NULL);
	assert(bheadp != NULL);
	for (bp = bheadp; bp != NULL; bp = bp->b_next) {
		if (bp->b_next == curbp || (curbp == bheadp && bp->b_next == NULL))
			prev = bp;
	}
	if (prev == NULL || prev == curbp)
		return;
	disassociate_b(curwp);
	curbp = prev;
	associate_b2w(curbp,curwp);
}

char* get_buffer_name(buffer_t *bp)
{
	assert(bp->b_bname != NULL);
	return bp->b_bname;
}

char* get_buffer_filename(buffer_t *bp)
{
	assert(bp->b_fname != NULL);
	return bp->b_fname;
}

char* get_buffer_modeline_name(buffer_t *bp)
{
	static char named[NAME_MAX + 32];
	char *name = bp->b_fname[0] != '\0' ? bp->b_fname : bp->b_bname;

	if (bp->b_shard_label[0] == '\0')      /* shard.c: " [3/41]" */
		return name;
	snprintf(named, sizeof named, "%s%s", name, bp->b_shard_label);
	return named;
}

int count_buffers()
{
	buffer_t* bp;
	int i;

	for (i=0, bp=bheadp; bp != NULL; bp = bp->b_next)
		i++;

	return i;
}

int modified_buffers()
{
	buffer_t* bp;

	for (bp=bheadp; bp != NULL; bp = bp->b_next)
		if (!(bp->b_flags & B_SPECIAL) && bp->b_flags & B_MODIFIED)
			return TRUE;

	return FALSE;
}

int delete_buffer_byname(char *bname)
{
	buffer_t *bp = find_buffer(bname, FALSE);
	int bcount = count_buffers();

	if (bp == NULL) return FALSE;

	/* if last buffer, create a scratch buffer */
	if (bcount == 1) {
		bp = find_buffer(str_scratch, TRUE);
	}

	/* switch out of buffer if we are the current buffer */
	if (bp == curbp)
		show_other_buffer(bp);
	assert(bp != curbp);
	delete_buffer(bp);
	return TRUE;
}


int select_buffer(char *bname)
{
	buffer_t *bp = find_buffer(bname, TRUE);

	assert(bp != NULL);
	assert(curbp != NULL);

	disassociate_b(curwp);
	curbp = bp;
	associate_b2w(curbp,curwp);
	return TRUE;
}

/* a version of save buffer specifically for calling by lisp */
int save_buffer_byname(char *bname)
{
	buffer_t *bp = find_buffer(bname, FALSE);

	if (bp == NULL) return FALSE;
	if (bp->b_fname[0] == '\0') return FALSE;

	return save_buffer(bp, bp->b_fname);
}

char *get_current_bufname()
{
	assert(curbp != NULL);
	return get_buffer_name(curbp);
}

void list_buffers()
{
	buffer_t *bp;
	buffer_t *list_bp;
	char mod_ch, over_ch;
	char blank[] = " ";
	static char report_line[NAME_MAX + 40];
	char *bn;
	char *fn;

	list_bp = find_buffer(str_buffers, TRUE);

	disassociate_b(curwp); /* we are leaving the old buffer for a new one */
	curbp = list_bp;
	associate_b2w(curbp, curwp);
	clear_buffer(); /* throw away previous content */

	/*             12 1234567 12345678901234567 */
	insert_string("CO    Size Buffer           File\n");
	insert_string("-- ------- ------           ----\n");

	bp = bheadp;
	while (bp != NULL) {
		if (bp != list_bp) {
			mod_ch  = ((bp->b_flags & B_MODIFIED) ? '*' : ' ');
			over_ch = ((bp->b_flags & B_OVERWRITE) ? 'O' : ' ');
			bn = (bp->b_bname[0] != '\0' ? bp->b_bname : blank);
			fn = (bp->b_fname[0] != '\0' ? bp->b_fname : blank);
			sprintf(report_line, "%c%c %7d %-16s %s\n",  mod_ch, over_ch, bp->b_size, bn, fn);
			insert_string(report_line);
		}
		bp = bp->b_next;
	}
}
