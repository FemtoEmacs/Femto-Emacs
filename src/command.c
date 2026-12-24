/*
 * command.c, Femto Emacs, Hugh Barney, Public Domain, 2016
 * Derived from: Anthony's Editor January 93, (Public Domain 1991, 1993 by Anthony Howe)
 */

#include "header.h"
#include <sys/stat.h>

#ifdef _WIN32
#include <windows.h>
#endif

void beginning_of_buffer()
{
	curbp->b_point = 0;
	curwp->w_point = curbp->b_point;
}

void end_of_buffer()
{
	curbp->b_epage = curbp->b_point = pos(curbp, curbp->b_ebuf);
	curwp->w_point = curbp->b_point;
}

void quit_ask()
{
	if (term_running() > 0) {       /* terminal.c: shells still run */
		screen_mvaddstr(MSGLINE, 0, "A terminal is still running; quit anyway (y/n) ?");
		screen_clrtoeol();
		if (!yesno(FALSE))
			return;
	}
	if (modified_buffers() > 0) {
		screen_mvaddstr(MSGLINE, 0, str_modified_buffers);
		screen_clrtoeol();
		if (!yesno(FALSE))
			return;
	}
	quit();
}

/* flag = default answer, FALSE=n, TRUE=y */
int yesno(int flag)
{
	int ch;

	screen_addstr(flag ? str_yes : str_no);
	/* The question is asked on the message line, so the screen's
	 * own cursor must show there, even when point is in M-x term,
	 * whose display hides it (14 November 2026). */
	screen_cursor_shown(1);
	screen_refresh();
	ch = read_nonmouse_key_byte();
	if (ch == '\r' || ch == '\n')
		return (flag);
	return (tolower(ch) == str_yes[1]);
}

void quit()
{
	done = 1;
}

void redraw()
{
	screen_clear();
	mark_all_windows();
	update_display();
}

/*
 * The primitives: one code point back or forward, then over the folds.
 * Scripts call them (forward-char, backward-char) and count on one code
 * point a step, as Emacs's forward-char does.
 */
void left()
{
	int n = prev_utf8_char_size();

	while (0 < curbp->b_point && n-- > 0)
		--curbp->b_point;
	if (curbp->b_nfolds) curbp->b_point = fold_skip_backward(curbp, curbp->b_point);
}

void right()
{
	int n = utf8_size(*ptr(curbp,curbp->b_point));

	while ((curbp->b_point < pos(curbp, curbp->b_ebuf)) && n-- > 0)
		++curbp->b_point;
	if (curbp->b_nfolds) curbp->b_point = fold_skip_forward(curbp, curbp->b_point);
}

/*
 * The commands C-b, C-f and the arrows (key.c): a letter and the combining
 * accents after it are one press, and so are a flag, joined emoji and an
 * emoji with its variation selector (cluster_boundary, display.c), as in
 * Emacs, whose command loop takes
 * point out of such a group after a command (e + U+0301); backspace and
 * C-d still delete one code point, so an accent can be removed alone.
 * With M-x toggle-utf8-fix off, they stop between the letter and the
 * accent, as before 18 November 2026.
 */
void backward_character()
{
	left();
	while (utf8_fix && 0 < curbp->b_point && !cluster_boundary(curbp, curbp->b_point))
		left();
}

void forward_character()
{
	right();
	while (utf8_fix && curbp->b_point < document_size(curbp) &&
	       !cluster_boundary(curbp, curbp->b_point))
		right();
}

/* look back 2,3,4 chars and determine utf8 size otherwise default to 1 byte */
/*
int prev_utf8_char_size()
{
	int n;
	for (n=2;n<5;n++)
		if (0 < curbp->b_point - n && (utf8_size(*(ptr(curbp, curbp->b_point - n))) == n))
			return n;
	return 1;
}
*/

int prev_utf8_char_size()
{
	int n;
	for (n=2;n<5;n++)
		if (-1 < curbp->b_point - n && (utf8_size(*(ptr(curbp, curbp->b_point - n))) == n))
			return n;

	return 1;
}

void up()
{
	curbp->b_point = lncolumn(curbp, upup(curbp, curbp->b_point),curbp->b_col);
}

void down()
{
	curbp->b_point = lncolumn(curbp, dndn(curbp, curbp->b_point),curbp->b_col);
}

/*
 * The mouse (get_key has decoded the event into mouse_*): pressing the
 * left button moves the cursor there, selecting the window clicked in;
 * dragging selects a region, which stays active after the release.  The
 * wheel scrolls the window under the pointer (scroll_window).
 */
static int mouse_dragging = 0;
static int mouse_moved = 0;
static point_t mouse_old_mark = NOMARK;

/* the id of the mode line button under a pressed mouse button, or -1 */
static int menu_down_row = -1, menu_down_index = -1;

/* Hover help never selects a pane or runs the button. Restore a previous
 * message only if no subsequent command has replaced our hint. */
static int hover_id = -1;
static char hover_previous[TEMPBUF], hover_message[TEMPBUF];
void clear_button_hover(void)
{
 if (hover_id >= 0 && strcmp(msgline, hover_message) == 0) {
  snprintf(msgline, TEMPBUF, "%s", hover_previous);
  msgflag = TRUE;
 }
 hover_id = -1;
}

/* (fe-mouse-kind): the mouse event just read, for a script that reads
 * keys itself (the Org headings): "press", "release", "drag", "wheel" or
 * "move" */
char *fe_mouse_kind(void)
{
	int b = mouse_button;

	if (b & 64) return "wheel";
	if (b & 32) return (b & 3) == 3 ? "move" : "drag";
	return mouse_release ? "release" : "press";
}

void editor_mouse_event()
{
	int b = mouse_button;

 if ((b & 32) && (b & 3) == 3) {
  int id = menu_hit(mouse_row, mouse_col);
  if (id != hover_id) {
   clear_button_hover();
   if (id >= 0) {
    char arg[16];
    snprintf(hover_previous, sizeof hover_previous, "%s", msgline);
    snprintf(arg, sizeof arg, "%d", id);
    call_lisp_event("menu-hover", arg);
    snprintf(hover_message, sizeof hover_message, "%s", msgline);
    hover_id = id;
   }
  }
  msgflag = TRUE; /* passive motion must not erase an unrelated message */
  return;
 }
 clear_button_hover();

	if (b & 64) {                   /* wheel: 64 up, 65 down (66, 67 sideways) */
		if ((b & 3) < 2 && select_screen_window(mouse_row, mouse_col))
			scroll_window((b & 1) ? WHEEL_ROWS : -WHEEL_ROWS);
		return;
	}
	if (menu_down_index >= 0 && (mouse_release || (b & 32))) {
		/*
		 * A button of the mode line menu acts when it is released, as
		 * buttons do: a page that waits for a key (help, say) must not
		 * take the release for one, and moving off before letting go
		 * cancels.  It stays lit a moment, even after a quick click.
		 */
		if (mouse_release) {
			int index = menu_down_index;
			int same = (mouse_row == menu_down_row &&
				    menu_hit(mouse_row, mouse_col) == index);
			menu_down_index = -1;
			update_display();
			screen_pause(120);
			menu_press(-1, -1);
			update_display();
			if (same) {
				char arg[16];
				snprintf(arg, sizeof arg, "%d", index);
				call_lisp_event("menu", arg);
			}
		}
		return;
	}
	if (mouse_release) {
		int selected = (mouse_dragging && mouse_moved && mark_active);
		if (mouse_dragging && !mouse_moved) {
			/* a plain click: leave the mark as it was */
			curbp->b_mark = mouse_old_mark;
			mark_active = 0;
		}
		mouse_dragging = 0;
		/* a drag selected text: Lisp may copy it (copy-on-select) */
		if (selected)
			call_lisp_event("select", "");
		return;
	}
	if (b & 32) {                   /* motion with a button down */
		if (!mouse_dragging || (b & 3) != 0)
			return;
		if (window_position(curwp, mouse_row, mouse_col)) {
			mouse_moved = 1;
			mark_active = (curbp->b_mark != NOMARK && curbp->b_mark != curbp->b_point);
		}
		return;
	}
	if ((b & 3) != 0)               /* only the left button */
		return;
	{
		/*
		 * a button of the mode line: the press selects that window and
		 * lights the button; the release runs it (see above)
		 */
		int index = menu_hit(mouse_row, mouse_col);
		if (index >= 0) {
			(void) goto_screen_position(mouse_row, mouse_col);
			mouse_dragging = 0;
			menu_press(mouse_row, index);
			menu_down_row = mouse_row;
			menu_down_index = index;
			return;
		}
	}
	if (!goto_screen_position(mouse_row, mouse_col))
		return;
	mouse_old_mark = curbp->b_mark;
	curbp->b_mark = curbp->b_point;
	mark_active = 0;
	mouse_dragging = 1;
	mouse_moved = 0;
}

/* put the line with the cursor in the middle of the window */
void recenter()
{
	point_t p = segstart(curbp, lnstart(curbp, curbp->b_point), curbp->b_point);
	int i = curwp->w_rows / 2;

	while (i-- > 0 && p > 0)
		p = upup(curbp, p);
	curbp->b_page = p;
	redraw();
}

void lnbegin()
{
	curbp->b_point = segstart(curbp, lnstart(curbp,curbp->b_point), curbp->b_point);
}

/*
 * M-x move-beginning-of-line, M-x move-end-of-line: the ends of the line,
 * however long, where C-a and C-e go to the ends of the row shown (as
 * Emacs's beginning-of-visual-line and end-of-visual-line).  The names are
 * Emacs's.  The line is the one the buffer holds: in a file in shards, a
 * line cut between two shards ends at the shard's end; in a narrowed
 * buffer, at the edge of the part shown.  Over a folded Org heading the
 * line ends where the heading's text ends, before its "...": the newline
 * there is the fold's first byte, which is shown.  The end is found with
 * memchr, a run of the text at a time: a line of 35 MB takes milliseconds.
 */
void move_beginning_of_line(void)
{
	point_t p = lnstart(curbp, curbp->b_point), start = visible_start(curbp);
	curbp->b_point = p < start ? start : p;
}

void move_end_of_line(void)
{
	point_t p = curbp->b_point, end = visible_end(curbp);
	point_t gap = curbp->b_gap - curbp->b_buf;

	while (p < end) {
		const char_t *run, *nl;
		point_t len;
		if (p < gap) { run = curbp->b_buf + p; len = (gap < end ? gap : end) - p; }
		else { run = curbp->b_egap + (p - gap); len = end - p; }
		nl = memchr(run, '\n', (size_t) len);
		if (nl != NULL) { p += nl - run; break; }
		p += len;
	}
	curbp->b_point = p;
}

void lnend()
{
	point_t from = curbp->b_point;
	point_t next = dndn(curbp, from);

	curbp->b_point = next;
	/* on the last line of a file without a final newline, dndn() stops at
	   the end of the buffer, which already is the end of the line.  So it
	   does on the empty line after a final newline: there the cursor is at
	   the end already, and stays (it went back to the end of the line
	   before; Eduardo, dem-open-parens.scm, 25 November 2026) */
	if (next < document_size(curbp) ||
	    (next > from && *ptr(curbp, next - 1) == '\n'))
		left();
}

/*
 * M-b and M-f of the C table.  They compare positions, not pointers: with
 * the gap at the start, b_buf < ptr(0) let point go to -1, and the byte at
 * the end of the text was read one past the buffer.  M-b stops on the
 * first byte of a character, never inside one (tests/fuzz-core.c found
 * both, 21 November 2026).
 */
void backward_word()
{
	point_t p = curbp->b_point, size = document_size(curbp);
	while (p > 0 && (p >= size || !isspace(*ptr(curbp, p))))
		--p;
	while (p > 0 && isspace(*ptr(curbp, p)))
		--p;
	while (p > 0 && (*ptr(curbp, p) & 0xC0) == 0x80)
		--p;
	curbp->b_point = p;
}

/*
 * Scroll the current window N screen rows: N > 0 shows text further down
 * (the text moves up), N < 0 text further up.  The cursor stays where it
 * is while it is visible; when it would leave the window it goes to the
 * nearest visible row, as in Emacs.  The text stops at its last row.
 */
void scroll_window(int n)
{
	point_t size = document_size(curbp);
	point_t page = curbp->b_page;
	int rows = curwp->w_rows;

	if (rows < 2)
		return;
	if (n > rows - 1) n = rows - 1;
	if (n < -(rows - 1)) n = -(rows - 1);
	for (; n > 0; n--) {            /* down the text */
		point_t next = dndn(curbp, page);
		if (next <= page || next >= size)
			break;
		page = next;
	}
	for (; n < 0 && page > 0; n++)  /* up the text */
		page = upup(curbp, page);
	curbp->b_page = page;

	if (curbp->b_point < page) {
		curbp->b_point = page;  /* the cursor was above the window */
	} else {
		/* the start of the last visible row, and of the row after it */
		point_t last = page, after;
		int i;
		for (i = 1; i < rows; i++) {
			point_t next = dndn(curbp, last);
			if (next <= last || next >= size) break;
			last = next;
		}
		after = dndn(curbp, last);
		if (after > last && after < size && curbp->b_point >= after)
			curbp->b_point = last;  /* below the window */
	}
	curwp->w_update = TRUE;
}

void forward_page()
{
	/* the cursor keeps its row in the window; b_row counts from the top
	 * of the screen, so a lower window's top must come off */
	int row = curbp->b_row - curwp->w_top;
	if (row < 0 || row >= curwp->w_rows)
		row = 0;
	curbp->b_page = curbp->b_point = upup(curbp, curbp->b_epage);
	while (0 < row--)
		down();
	curbp->b_epage = pos(curbp, curbp->b_ebuf);
}

void backward_page()
{
	int i = curwp->w_rows;
	while (0 < --i) {
		curbp->b_page = upup(curbp, curbp->b_page);
		up();
	}
}

void forward_word()
{
	point_t p = curbp->b_point, size = document_size(curbp);
	while (p < size && !isspace(*ptr(curbp, p)))
		++p;
	while (p < size && isspace(*ptr(curbp, p)))
		++p;
	curbp->b_point = p;
}

/* A read-only buffer refuses every change: say so, and return 1. */
int read_only_refuses(void)
{
	if (curbp == NULL || !(curbp->b_flags & B_READONLY)) return 0;
	if (term_state(curbp) == 2)
		msg("Terminal copy mode: C-c C-k returns to the shell");
	else
		msg("Buffer is read-only (M-x read-only or C-x C-q to edit)");
	return 1;
}

/* standard insert at the keyboard */
/*
 * The length of the complete UTF-8 character at S, or 0 if S does not start
 * with one: a continuation byte alone, a lead byte without all its
 * continuation bytes (the '\0' ends them), or a byte from 80 up that starts
 * no character (C0, C1, F5 to FF).  Lean/utf8-cursor.lean, readKey.
 */
static int complete_char(const char_t *s)
{
	int n, k;

	if (s[0] < 0x80) return 1;
	if (s[0] < 0xC2 || s[0] > 0xF4) return 0;
	n = utf8_size(s[0]);
	for (k = 1; k < n; k++)
		if ((s[k] & 0xC0) != 0x80) return 0;
	return n;
}

/*
 * M-x toggle-utf8-fix (emacs-keys.scm), to show what the fixes of 18
 * November 2026 changed: 0 types stray bytes as they are, lets fe_fold take
 * ends inside a character, and stops C-f and C-b between a letter and its
 * combining accent, as before.
 */
int utf8_fix = 1;

/* (fe-utf8-fix ON): 1 on, 0 off, -1 leaves it; the setting */
long fe_utf8_fix(long on)
{
	if (on >= 0) utf8_fix = on != 0;
	return utf8_fix;
}

void insert()
{
	static const char_t replacement[] = { 0xEF, 0xBF, 0xBD };  /* U+FFFD */
	char_t the_char[5], old[4];
	const char_t *in = input;
	point_t start;
	int bytes, replaced = 0;

	if (read_only_refuses()) return;
	/*
	 * Only complete characters go into the text; anything else is typed
	 * as U+FFFD.  A stray byte inserted as it is would leave the text
	 * malformed, and C-b or C-f could then stop inside a character.
	 */
	if (!utf8_fix) {
		bytes = utf8_size(*in);
		if ((int)strlen((const char *)in) < bytes) bytes = 1;
	} else if ((bytes = complete_char(in)) == 0) {
		in = replacement;
		bytes = 3;
	}
	memcpy(the_char, in, (size_t)bytes);
	if (the_char[0] == '\r') the_char[0] = '\n';
	the_char[bytes] = '\0';
	assert(curbp->b_gap <= curbp->b_egap);
	if (curbp->b_egap - curbp->b_gap < bytes && !growgap(curbp, CHUNK))
		return;
	start = curbp->b_point = movegap(curbp, curbp->b_point);
	/* Overwrite one whole character, whose UTF-8 length may differ. */
	if ((curbp->b_flags & B_OVERWRITE) && *input != '\r' &&
	    start < document_size(curbp) && *curbp->b_egap != '\n') {
		replaced = utf8_size(*curbp->b_egap);
		if (replaced > document_size(curbp) - start)
			replaced = (int)(document_size(curbp) - start);
		memcpy(old, curbp->b_egap, (size_t)replaced);
		curbp->b_egap += replaced;
	}
	/* Insert the complete character before reporting it or repainting. */
	memcpy(curbp->b_gap, the_char, (size_t)bytes);
	curbp->b_gap += bytes;
	if (replaced) record_change(curbp, 'd', start, old, replaced);
	record_change(curbp, 'i', start, the_char, bytes);
	curbp->b_point = pos(curbp, curbp->b_egap);
	add_mode(curbp, B_MODIFIED);
}

void backsp()
{
	char_t the_char[7]; /* the deleted char, allow 6 unsigned chars plus a null */
	int n = prev_utf8_char_size();

	if (read_only_refuses()) return;
	curbp->b_point = movegap(curbp, curbp->b_point);
	undoset();

	if (curbp->b_buf < (curbp->b_gap - (n - 1)) ) {
		curbp->b_gap -= n; /* increase start of gap by size of char */
		add_mode(curbp, B_MODIFIED);

		/* the backspaced bytes, for undo */
		memcpy(the_char, curbp->b_gap, n);
		the_char[n] = '\0';
		curbp->b_point = pos(curbp, curbp->b_egap);
		record_change(curbp, 'd', curbp->b_point, the_char, n);
	}

	curbp->b_point = pos(curbp, curbp->b_egap);
}

void delete()
{
	char_t the_char[7]; /* the deleted char, allow 6 unsigned chars plus a null */
	int n;

	if (read_only_refuses()) return;
	curbp->b_point = movegap(curbp, curbp->b_point);
	undoset();
	n = utf8_size(*(ptr(curbp, curbp->b_point)));
	/* a lead byte without its continuation bytes (a file cut inside a
	   character) announces more bytes than are left: the gap went past
	   the buffer (tests/fuzz-core.c, 21 November 2026) */
	if (n > curbp->b_ebuf - curbp->b_egap)
		n = (int) (curbp->b_ebuf - curbp->b_egap);

	if (curbp->b_egap < curbp->b_ebuf) {
		/* record the deleted chars in the undo structure */
		memcpy(the_char, curbp->b_egap, n);
		the_char[n] = '\0'; /* null terminate, the deleted char(s) */
		//debug("deleted = '%s'\n", the_char);
		curbp->b_egap += n;
		curbp->b_point = pos(curbp, curbp->b_egap);
		add_mode(curbp, B_MODIFIED);
		record_change(curbp, 'd', curbp->b_point, the_char, n);
	}
}

void i_gotoline()
{
	int line;

	if (getinput(m_goto, (char*)response_buf, STRBUF_S, F_CLEAR)) {
		line = atoi(response_buf);
		goto_line(line);
	}
}

void goto_line(int line)
{
	point_t p;

	if (curbp->b_shard) {                   /* shard.c: a line of the whole file */
		if (shard_goto_line(line)) msg(m_line, line);
		else msg(m_lnot_found, line);
		return;
	}

	p = line_to_point(line);
	if (p != -1) {
		curbp->b_point = p;
		msg(m_line, line);
	} else {
		msg(m_lnot_found, line);
	}
}

/*
 * C-x i of a file larger than undo keeps (*undo-limit*, undo.scm: 8 MB) is
 * refused.  Undo could not take the insertion back: undo.scm would drop the
 * group, and the older history with it, after the text had been copied
 * three times to reach it (the bridge's message, the program's memory, a
 * bytevector).  Deciding here, before anything is sent, costs nothing.
 * Without Scheme, nothing records undo, and the file is inserted.
 */
void insertfile()
{
	struct stat sb;

	if (read_only_refuses()) return;
	if (!getfilename(str_insert_file, (char*) response_buf, NAME_MAX)) return;
	/* undo off (*undo-mode* #f, undo.c): nothing to record, and no bytes
	 * to send for undo.scm to discard */
	if (lisp_events_present() && !undo_recording) {
		(void)insert_file(response_buf, INSERT_UNRECORDED);
		return;
	}
	if (stat(response_buf, &sb) == 0 && S_ISREG(sb.st_mode) && lisp_events_present()) {
		char size[32];
		snprintf(size, sizeof size, "%lld", (long long) sb.st_size);
		if (!call_lisp_event("undo-fits", size)) {
			long long n = (long long) sb.st_size;
			char amount[32];
			if (n < 1024) snprintf(amount, sizeof amount, "%lld bytes", n);
			else if (n < (1LL << 20)) snprintf(amount, sizeof amount, "%lld KB", n >> 10);
			else snprintf(amount, sizeof amount, "%lld MB", n >> 20);
			msg("Not inserted: %s is over *undo-limit*; C-x C-f opens it", amount);
			return;
		}
	}
	(void)insert_file(response_buf, TRUE);
}

void i_readfile()
{
	if (FALSE == getfilename(str_read, (char*)response_buf, NAME_MAX))
		return;

	readfile(response_buf);
}

void readfile(char *fname)
{
	buffer_t *bp = find_buffer_by_fname(fname);
	disassociate_b(curwp); /* we are leaving the old buffer for a new one */
	curbp = bp;
	associate_b2w(curbp, curwp);

	/* load the file if not already loaded */
	if (bp != NULL && bp->b_fname[0] == '\0') {
		if (!load_file(fname)) {
			msg(m_newfile, fname);
		}
		safe_strncpy(curbp->b_fname, fname, NAME_MAX);
		autosave_visited(curbp);        /* backup.c: newer work kept? */
		/* scripts: the file was just read into a new buffer (its -*-
		   line: file-variables.scm) */
		call_lisp_event("visit", fname);
	}
	
	undoset();
}

void savebuffer()
{
	if (curbp->b_fname[0] != '\0') {
		save_buffer(curbp, curbp->b_fname);
		return;
	} else {
		writefile();
	}
	screen_refresh();
}

char *rename_current_buffer(char *bname)
{
	char bufn[NBUFN];

	strcpy(bufn, bname);
	make_buffer_name_uniq(bufn);
	strcpy(curbp->b_bname, bufn);

	return curbp->b_bname;
}

/*
 * Another buffer that visits FN, or NULL.  C-x C-w (and C-x C-s in a buffer
 * without a file) wrote over a file open in another buffer, and both then
 * visited it: the other, not modified, no longer showed its file; and
 * over any existing file without asking, where Emacs asks (regression
 * save-as-asks, tests/sim-editor.sh, seed 98).
 */
static buffer_t *other_visitor(const char *fn)
{
	extern int same_file(const char *, const char *);
	buffer_t *bp;
	for (bp = bheadp; bp != NULL; bp = bp->b_next)
		if (bp != curbp && bp->b_fname[0] && same_file(fn, bp->b_fname)) return bp;
	return NULL;
}

void writefile()
{
	safe_strncpy(response_buf, curbp->b_fname, NAME_MAX);
	if (getfilename_default(str_write, (char*)response_buf, NAME_MAX)) {
		extern int save_overwrites;     /* gap.c: the file named is written */
		extern int same_file(const char *, const char *);
		buffer_t *other = other_visitor(response_buf);
		struct stat st;
		int saved;
		if (other != NULL) {
			msg("%s is open in buffer %s: save it there, or C-x k it first", response_buf, other->b_bname);
			return;
		}
		if (stat(response_buf, &st) == 0 && !(curbp->b_fname[0] && same_file(response_buf, curbp->b_fname))) {
			char question[NAME_MAX + 40];
			snprintf(question, sizeof question, "%s exists; overwrite (y/n) ?", response_buf);
			screen_mvaddstr(MSGLINE, 0, question);
			screen_clrtoeol();
			if (!yesno(FALSE)) {
				msg("Not written");
				return;
			}
		}
		save_overwrites = 1;
		saved = save_buffer(curbp, response_buf);
		save_overwrites = 0;
		if (saved == TRUE) {
			safe_strncpy(curbp->b_fname, response_buf, NAME_MAX);
			// FIXME - what if name already exists, in editor
			// FIXME? - do we want to change the name of the buffer when we save_as ?
			make_buffer_name(curbp->b_bname, curbp->b_fname);
		}
	}
}

/* Normal mode's :w FILE (normal.scm): C-x C-w without the prompt.  1
 * saved; 0 not saved; -1 FILE is another file that exists, and FORCE (:w!)
 * was not given; -2 another buffer visits FILE (vim's E139, with ! too). */
int fe_write_file(char *name, int force)
{
	extern int save_overwrites;     /* gap.c: the file named is written */
	struct stat st;
	int saved;

	if (name == NULL || name[0] == '\0' || strlen(name) >= NAME_MAX) return 0;
	if (other_visitor(name) != NULL) return -2;     /* vim: E139, even with ! */
	if (!force && strcmp(name, curbp->b_fname) != 0 && stat(name, &st) == 0) return -1;
	save_overwrites = 1;
	saved = save_buffer(curbp, name);
	save_overwrites = 0;
	if (saved != TRUE) return 0;
	safe_strncpy(curbp->b_fname, name, NAME_MAX);
	make_buffer_name(curbp->b_bname, curbp->b_fname);
	return 1;
}

void killbuffer()
{
	buffer_t *kill_bp = curbp;
	buffer_t *bp;
	int bcount = count_buffers();

	/* do nothing if only buffer left is the scratch buffer */
	if (bcount == 1 && 0 == strcmp(get_buffer_name(curbp), str_scratch))
              return;

	if (!(curbp->b_flags & B_SPECIAL) && curbp->b_flags & B_MODIFIED) {
		screen_mvaddstr(MSGLINE, 0, str_notsaved);
		screen_clrtoeol();
		if (!yesno(FALSE))
			return;
	}

	/* create a scratch buffer */
	if (bcount == 1) {
		bp = find_buffer(str_scratch, TRUE);
		assert(bp != NULL); /* stops the compiler complaining */
	}

	show_other_buffer(kill_bp);
	assert(kill_bp != curbp);
	delete_buffer(kill_bp);
}

/*
 * C-space: set the mark where the cursor is and make the region active
 * (it is shaded until the text changes or C-g).  Again at the same place
 * deactivates the region.
 */
void i_set_mark()
{
	if (curbp->b_mark == curbp->b_point && mark_active) {
		mark_active = 0;
		msg("Mark deactivated");
		return;
	}
	curbp->b_mark = curbp->b_point;
	mark_active = 1;
	msg(str_mark);
}

void set_mark()
{
	curbp->b_mark = (curbp->b_mark == curbp->b_point ? NOMARK : curbp->b_point);
}

void unmark()
{
	assert(curbp != NULL);
	curbp->b_mark = NOMARK;
}

void toggle_overwrite_mode() {
	if (curbp->b_flags & B_OVERWRITE)
		curbp->b_flags &= ~B_OVERWRITE;
	else
		curbp->b_flags |= B_OVERWRITE;
}

void killtoeol()
{
	/* at the end of the text there is nothing to kill, and no byte to read
	   (tests/fuzz-core.c, 21 November 2026) */
	if (curbp->b_point >= document_size(curbp))
		return;
	/* point = start of empty line or last char in file */
	if (*(ptr(curbp, curbp->b_point)) == 0xa || (curbp->b_point + 1 == ((curbp->b_ebuf - curbp->b_buf) - (curbp->b_egap - curbp->b_gap))) ) {
		delete();
	} else {
		curbp->b_mark = curbp->b_point;
		lnend();
		copy_cut(TRUE);
	}
}

int i_check_region()
{
	if (curbp->b_mark == NOMARK) {
		msg(m_nomark);
		return FALSE;
	}

	if (curbp->b_point == curbp->b_mark) {
		msg(m_noregion);
		return FALSE;
	}
	return TRUE;
}

void copy() {
	if (i_check_region() == FALSE) return;
	copy_cut(FALSE);
	mark_active = 0;
}

void cut() {
	if (i_check_region() == FALSE) return;
	copy_cut(TRUE);
}

void copy_cut(int cut)
{
	char_t *p;
	if (cut && read_only_refuses()) return;
	/* if no mark or point == marker, nothing doing */
	if (curbp->b_mark == NOMARK || curbp->b_point == curbp->b_mark)
		return;
	if (scrap != NULL) {
		free(scrap);
		scrap = NULL;
	}

	if (curbp->b_point < curbp->b_mark) {
		/* point above mark: move gap under point, region = mark - point */
		(void) movegap(curbp, curbp->b_point);
		/* moving the gap can impact the pointer so sure get the pointer after the move */
		p = ptr(curbp, curbp->b_point);
		nscrap = curbp->b_mark - curbp->b_point;
	} else {
		/* if point below mark: move gap under mark, region = point - mark */
		(void) movegap(curbp, curbp->b_mark);
		/* moving the gap can impact the pointer so sure get the pointer after the move */
		p = ptr(curbp, curbp->b_mark);
		nscrap = curbp->b_point - curbp->b_mark;
	}
	if ((scrap = (char_t*) malloc(nscrap + 1)) == NULL) {
		msg(m_alloc);
	} else {
		undoset();
		(void) memcpy(scrap, p, nscrap * sizeof (char_t));
		*(scrap + nscrap) = '\0';  /* null terminate for insert_string */
		if (!chez_tester_clipboard_isolated()) {
			screen_set_clipboard((char *) scrap);  /* the system clipboard, in the GUI */
			clipboard_copied_scrap();       /* interface.c: as it keeps it */
		}
		if (cut) {
			//debug("CUT: pt=%ld nscrap=%d\n", curbp->b_point, nscrap);
			record_change(curbp, 'd', (curbp->b_point < curbp->b_mark ? curbp->b_point : curbp->b_mark), scrap, nscrap);
			curbp->b_egap += nscrap; /* if cut expand gap down */
			curbp->b_point = pos(curbp, curbp->b_egap); /* set point to after region */
			add_mode(curbp, B_MODIFIED);
			run_kill_hook(curbp->b_bname);
			msg(m_cut, nscrap);
		} else {
			msg(m_copied, nscrap);
		}
		unmark();
	}
}

unsigned char *get_scrap()
{
	return scrap;
}

/*
 * set the scrap pointer, a setter for external interface code
 * ptr must be a pointer to a malloc'd NULL terminated string
 */
void set_scrap(unsigned char *ptr)
{
	assert(ptr != NULL);
	set_scrap_len(ptr, (point_t) strlen((char *) ptr));
}

/* the same, of LEN bytes (NUL bytes in them: a paste from the clipboard),
 * still followed by a NUL */
void set_scrap_len(unsigned char *ptr, point_t len)
{
	if (scrap != NULL && scrap != ptr) free(scrap);
	assert(ptr != NULL);
	scrap = ptr;
	nscrap = len;
}

/* C-y: the NSCRAP bytes of the scrap, NUL bytes included -- C-w of a text
 * with a NUL in it then C-y gave back the text up to the NUL */
void paste()
{
	insert_bytes((char *) scrap, scrap ? (int) nscrap : 0);
}

/* Terminal Paste is one edit, not a sequence of typed Markdown commands.
 * Keep collecting through the closing frame even after an allocation/size
 * failure, so discarded paste bytes never become editor commands. */
#ifndef TERMINAL_PASTE_LIMIT
#define TERMINAL_PASTE_LIMIT (16U * 1024U * 1024U)
#endif
static int paste_byte(char **text, size_t *len, size_t *capacity, int c)
{
    if (*len == TERMINAL_PASTE_LIMIT) return 1;
    if (*len == *capacity) {
        size_t cap = *capacity ? *capacity * 2 : 4096;
        if (cap > TERMINAL_PASTE_LIMIT) cap = TERMINAL_PASTE_LIMIT;
        char *grown = realloc(*text, cap);
        if (grown == NULL) return 2;
        *text = grown; *capacity = cap;
    }
    (*text)[(*len)++] = (char)c;
    return 0;
}
extern void fe_insert_bytes(long, char *, long);
void paste_bracketed(void)
{
    static const unsigned char end[] = "\033[201~";
    char *text = NULL;
    size_t len = 0, capacity = 0, matched = 0, i, out;
    int failure = 0, c;
    key_bulk(1);                        /* key.c: the paste read in blocks */
    for (;;) {
        c = read_key_byte();
        if (c < 0) { key_bulk(0); free(text); msg("Incomplete paste; nothing inserted"); return; }
        if (c == end[matched]) {
            if (++matched == sizeof(end) - 1) break;
            continue;
        }
        for (i = 0; i < matched; ++i)
            if (!failure) failure = paste_byte(&text, &len, &capacity, end[i]);
        matched = 0;
        if (c == end[0]) matched = 1;
        else if (!failure) failure = paste_byte(&text, &len, &capacity, c);
    }
    key_bulk(0);
    if (failure) {
        free(text);
        if (failure == 1) msg("Paste exceeds %u bytes; nothing inserted", TERMINAL_PASTE_LIMIT);
        else msg(m_alloc);
        return;
    }
    /* Terminal emulators may send CR or CRLF for clipboard line ends. */
    for (i = out = 0; i < len; ++i) {
        if (text[i] == '\r') {
            text[out++] = '\n';
            if (i + 1 < len && text[i + 1] == '\n') ++i;
        } else text[out++] = text[i];
    }
    if (out && !read_only_refuses() && !(curbp->b_flags & B_OVERWRITE))
        fe_insert_bytes(curbp->b_point, text, (long)out);
    free(text);
}

void insert_string(char *str)
{
	insert_bytes(str, (str == NULL) ? 0 : (int) strlen(str));
}

void insert_bytes(char *str, int len)
{

	if (read_only_refuses()) return;
	if (curbp->b_flags & B_OVERWRITE)
		return;
	if (len <= 0) {
		msg(m_empty);
	} else if (len < curbp->b_egap - curbp->b_gap || growgap(curbp, len)) {
		curbp->b_point = movegap(curbp, curbp->b_point);
		undoset();
		//debug("INS STR: pt=%ld len=%d\n", curbp->b_point, strlen((char *)str));
		record_change(curbp, 'i', curbp->b_point, (char_t *) str, len);
		memcpy(curbp->b_gap, str, len * sizeof (char_t));
		curbp->b_gap += len;
		curbp->b_point = pos(curbp, curbp->b_egap);
		add_mode(curbp, B_MODIFIED);
	}
}

/*
 * append a string to the end of a buffer
 */
void append_string(buffer_t *bp, char *str)
{
	int len = (str == NULL) ? 0 : strlen(str);

	assert(bp != NULL);
	if (len == 0) return;

	/* goto end of buffer */
	bp->b_epage = bp->b_point = pos(bp, bp->b_ebuf);

	if (len < bp->b_egap - bp->b_gap || growgap(bp, len)) {
		bp->b_point = movegap(bp, bp->b_point);
		undoset();
		record_change(bp, 'i', bp->b_point, (char_t *) str, len);
		memcpy(bp->b_gap, str, len * sizeof (char_t));
		bp->b_gap += len;
		bp->b_point = pos(bp, bp->b_egap);
		add_mode(curbp, B_MODIFIED);
		bp->b_epage = bp->b_point = pos(bp, bp->b_ebuf); /* goto end of buffer */

		/* if window is displayed mark all windows for update */
		if (bp->b_cnt > 0) {
			b2w_all_windows(bp);
			mark_all_windows();
		}
	}
}

void log_debug_message(char *format, ...)
{
	char buffer[256];
	va_list args;

	va_start(args, format);
	vsprintf(buffer, format, args);
	va_end(args);

	log_message(buffer);
}

void log_message(char *str)
{
	buffer_t *bp = find_buffer("*messages*", TRUE);
	assert(bp != NULL);
	append_string(bp, str);
}

void showpos()
{
	int current, lastln = 0, column = point_column(curbp);
	point_t end_p = pos(curbp, curbp->b_ebuf);

	get_line_stats(&current, &lastln);

	if (curbp->b_point == end_p) {
		msg(str_endpos, current, lastln, column,
			curbp->b_point, ((curbp->b_ebuf - curbp->b_buf) - (curbp->b_egap - curbp->b_gap)));
	} else {
		msg(str_pos, screen_unctrl(*(ptr(curbp, curbp->b_point))), *(ptr(curbp, curbp->b_point)),
			current, lastln, column,
			curbp->b_point, ((curbp->b_ebuf - curbp->b_buf) - (curbp->b_egap - curbp->b_gap)));
	}
}

char* get_temp_file()
{
#ifdef _WIN32
	static char temp_file[MAX_PATH + 1];
	char dir[MAX_PATH + 1];

	if (GetTempPathA(sizeof(dir), dir) == 0 ||
	    GetTempFileNameA(dir, "fe", 0, temp_file) == 0) {
		msg("Failed to create temp file");
		safe_strncpy(temp_file, "chezemax.tmp", sizeof(temp_file));
	}
	return temp_file;
#else
	int result = 0;
	static char temp_file[] = TEMPFILE;

	strcpy(temp_file, TEMPFILE);
	result = mkstemp(temp_file);

	if (result == -1)
	{
		printf("Failed to create temp file\n");
		exit(1);
	}
	close(result);

	return temp_file;
#endif
}

/*
 * Show the paren matching the one near the cursor, as Emacs's
 * show-paren-mode does: a closing paren just before the cursor, or else an
 * opening paren under it.  (A closing paren under the cursor, with no
 * closing paren before it, is matched too, as FemtoEmacs always did.)  In
 * vim-mode and normal mode only the bracket under the cursor.  Both
 * parens are drawn with the brace face: b_paren_at and b_paren.
 */
static int closing_of(char c, char *open)
{
	switch (c) {
	case ')': *open = '('; return 1;
	case ']': *open = '['; return 1;
	case '}': *open = '{'; return 1;
	}
	return 0;
}

static int opening_of(char c, char *close)
{
	switch (c) {
	case '(': *close = ')'; return 1;
	case '[': *close = ']'; return 1;
	case '{': *close = '}'; return 1;
	}
	return 0;
}

void announce_offscreen_match(buffer_t *bp);

void match_parens()
{
	assert(curwp != NULL);
	buffer_t *bp = curwp->w_bufp;
	assert(bp != NULL);
	point_t size = document_size(bp);
	char other;

	bp->b_paren = NOPAREN;
	bp->b_paren_at = NOPAREN;
	if (buffer_is_empty(bp))
		return;

	/* In vim-mode and normal mode (2, 3) the cursor is on a character,
	   as in Vim: only the bracket under it counts, never the one before,
	   or % onto a closing paren would show its neighbour's pair. */
	char before = bp->b_point > 0 && bp->b_read_mode < 2
		? *ptr(bp, bp->b_point - 1) : 0;
	char at = bp->b_point < size ? *ptr(bp, bp->b_point) : 0;

	/* sexp.c: in Lisp, a paren in a string, a comment or #\( is not one,
	   and is neither matched nor matches (26 November 2026) */
	if (sexp_lisp_buffer(bp)) {
		long m;
		if (closing_of(before, &other) && sexp_match_paren(bp, bp->b_point - 1, &m)) {
			bp->b_paren_at = bp->b_point - 1;
			bp->b_paren = (point_t) m;
		} else if ((opening_of(at, &other) || closing_of(at, &other)) &&
			   sexp_match_paren(bp, bp->b_point, &m)) {
			bp->b_paren_at = bp->b_point;
			bp->b_paren = (point_t) m;
		}
		announce_offscreen_match(bp);
		return;
	}

	if (closing_of(before, &other)) {
		bp->b_paren_at = bp->b_point - 1;
		match_paren_backwards(bp, other, before);
	} else if (opening_of(at, &other)) {
		bp->b_paren_at = bp->b_point;
		match_paren_forwards(bp, at, other);
	} else if (closing_of(at, &other)) {
		bp->b_paren_at = bp->b_point;
		match_paren_backwards(bp, other, at);
	}
	if (bp->b_paren == NOPAREN)
		bp->b_paren_at = NOPAREN;
	announce_offscreen_match(bp);
}

/*
 * A table or a definition can be longer than the window: then its matching
 * paren is off the screen and its highlight cannot be seen.  Say where it
 * is, as Emacs does, once each time the cursor arrives at the paren:
 *   Matches line 389:   :rows ((:cohort a :counts (20 12 5)))))
 */
void announce_offscreen_match(buffer_t *bp)
{
	static buffer_t *last_bp = NULL;
	static point_t last_at = NOPAREN;
	char line[80];
	point_t start, end, size = document_size(bp);
	int n = 0;

	if (bp->b_paren == NOPAREN) { last_at = NOPAREN; return; }
	if (bp == last_bp && bp->b_paren_at == last_at) return;
	last_bp = bp;
	last_at = bp->b_paren_at;
	/* the page is the last one drawn, so judge by distance too: a match
	 * a window's height away cannot be on the screen */
	{
		int lines = line_number(bp, bp->b_paren) - line_number(bp, bp->b_point);
		int rows = curwp != NULL ? curwp->w_rows : 20;
		if (lines < 0) lines = -lines;
		if (lines < rows - 1 && bp->b_paren >= bp->b_page && bp->b_paren < bp->b_epage) return;
		if (lines < 2) return;
	}

	/* the matching paren's line, trimmed to fit the message line */
	start = lnstart(bp, bp->b_paren);
	end = bp->b_paren + 1;
	while (end < size && *ptr(bp, end) != '\n' && end - start < 200) end++;
	if (end - start > 60) {
		if (bp->b_paren - start > 50) start = bp->b_paren - 50;
	}
	while (start < end && n < (int) sizeof(line) - 1) line[n++] = (char) *ptr(bp, start++);
	line[n] = '\0';
	msg("Matches line %d: %s", line_number(bp, bp->b_paren), line);
}

void match_paren_forwards(buffer_t *bp, char open_paren, char close_paren)
{
	int lcount = 0;
	int rcount = 0;
	point_t end = document_size(bp) - 1;
	point_t position = bp->b_paren_at;
	char c;

	while (position <= end) {
		c = *ptr(bp, position);
		if (c == open_paren)
			lcount++;
		if (c == close_paren)
			rcount++;
		if (lcount == rcount && lcount > 0) {
			bp->b_paren = position;
			return;
		}
		position++;
	}
	bp->b_paren = NOPAREN;
}

void match_paren_backwards(buffer_t *bp, char open_paren, char close_paren)
{
	int lcount = 0;
	int rcount = 0;
	point_t start = 0;
	point_t position = bp->b_paren_at;
	char c;

	while (position >= start) {
		c = *ptr(bp, position);
		if (c == open_paren)
			lcount++;
		if (c == close_paren)
			rcount++;
		if (lcount == rcount && lcount > 0) {
			bp->b_paren = position;
			return;
		}
		position--;
	}
	bp->b_paren = NOPAREN;
}

void i_describe_key()
{
	screen_mvaddstr(MSGLINE, 0, "Describe key ");
	screen_clrtoeol();

	do { input = get_key(key_map, &key_return); } while (key_return == &idle_key);

	if (key_return != NULL)
		msg("%s runs the command '%s'", key_return->key_name, key_return->key_desc);
	else
		msg("self insert %s", input);
}

void i_shell_command()
{
	if (getinput(str_shell_cmd, (char*)response_buf, NAME_MAX, F_CLEAR))
		shell_command(response_buf);
}

void shell_command(char *command)
{
	char sys_command[255];
	buffer_t *bp;
	char *output_file = get_temp_file();

	sprintf(sys_command, "%s > %s 2>&1", command, output_file);
	//debug("sys_command: '%s'\n", sys_command);

	if (0 != system(sys_command))
		return;

	bp = find_buffer(str_output, TRUE);
	disassociate_b(curwp); /* we are leaving the old buffer for a new one */
	curbp = bp;
	associate_b2w(curbp, curwp);

	load_file(output_file);
	msg(""); /* clear the msg line, dont display temp filename */
	safe_strncpy(curbp->b_bname, str_output, NBUFN);
}

int add_mode_global(char *mode_name)
{
	if (0 == strcmp(mode_name, "undo")) {
		global_undo_mode = 1;
		return 1;
	}
	return 0;
}

void version()
{
	msg(m_version);
}

char *get_version_string()
{
	return m_version;
}

char *whatKey= "";

/* Keys bound to "user-defined-function" are dispatched to the Lisp keymap */
/*
 * Every key is offered to the Lisp keymap first (see main.c); a key that
 * ends up here has no binding in Lisp and none in C.
 */
void keyboardDefinition()
{
	msg("%s is not bound", whatKey);
}

/* let Lisp know that a region was killed in buffer bufname */
void run_kill_hook(char *bufname)
{
	call_lisp_event("kill", bufname);
}

void log_debug(char *s)
{
	debug("%s", s);
}


/*
 * execute a lisp command type in atthe command prompt >
 * send any outout to the message line.  This avoids text
 * being sent to the current buffer which means the file
 * contents could get corrupted if you are running commands
 * on the buffers etc.
 * 
 * If the output is too big for the message line then send it to
 * a temp buffer called *list_output* and popup the window
 *
 */
void repl()
{
	char *output;
	buffer_t *bp;

	if (getinput("> ", lisp_query, TEMPBUF, F_CLEAR)) {
		output = malloc(LISP_IN_OUT);
		assert(output != NULL);
		call_lisp(lisp_query, output, LISP_IN_OUT);

		if (strlen(output) < 60) {
			msg("%s", output);
		} else {
			bp = find_buffer("*lisp_output*", TRUE);
			append_string(bp, output);
			append_string(bp, "\n");
			(void)popup_window(bp->b_bname);
		}
		free(output);
	}
}

/*
 * evaluate a block of lisp code encased between a start ( and end )
 *
 */
void eval_block(void) {
	point_t found, start, end;

	match_parens();
	/* not at a paren: the block that ends behind the cursor */
	if (curbp->b_paren == NOPAREN) {
		found = search_backwards(")");
		if (found == -1) {
			msg("No block behind cursor");
			return;
		}
		move_to_search_result(found);
		right();
		match_parens();
	}

	if (curbp->b_paren == NOPAREN) {
		msg("No block detected");
		return;
	}

	start = curbp->b_paren < curbp->b_paren_at ? curbp->b_paren : curbp->b_paren_at;
	end = (curbp->b_paren < curbp->b_paren_at ? curbp->b_paren_at : curbp->b_paren) + 1;
	curbp->b_mark = start;
	curbp->b_point = end;
	copy();
	assert(scrap != NULL);
	char *output = malloc(LISP_IN_OUT);
	assert(output != NULL);
	call_lisp((char *)scrap, output, LISP_IN_OUT);

	insert_string("\n");
	insert_string(output);
	insert_string("\n");
	free(output);

	/* later we will avoid using mark/point to grab the block */
	clear_message_line();
}

void resize_terminal(void)
{
	/* the windows keep their share of the new size (window.c) */
	relayout_windows();
	screen_clear();
}
