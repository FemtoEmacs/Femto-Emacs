/*
 * main.c, Femto Emacs, Hugh Barney, Public Domain, 2016
 * Derived from: Anthony's Editor January 93, (Public Domain 1991, 1993 by Anthony Howe)
 */

#include "header.h"
#include "sim.h"
#include <sys/stat.h>

/* Background handoffs may run only while the top-level editor waits for a
 * key, never inside a Scheme command, search or filename prompt. */
static int editor_idle_wait;
int editor_is_idle(void) { return editor_idle_wait; }
void editor_idle_poll(void)
{
 extern int chezweb_poll(void);
 int changed;
 if (!editor_idle_wait) return;
 editor_idle_wait = 0;
 meters_tick();                       /* meters.c: $CHEZWEB_METERS_MS */
 changed = autosave_idle();
 if (chezweb_poll()) changed = 1;
 if (call_lisp_event("idle", "") || msgflag) changed = 1;
 if (term_poll()) changed = 1;        /* terminal.c: the shells' output */
 if (changed) {
  update_display();
  screen_refresh();
  if (backdoor_on)
   backdoor_note("  shown: the cursor at screen row %d, column %d, in %s", curbp->b_row, curbp->b_col, curbp->b_bname);
 }
 editor_idle_wait = 1;
}

void editor_dispatch_key(void)
{
	buffer_t *before_bp;
	point_t before_size;
	before_bp = curbp;
	before_size = document_size(curbp);
	buffer_used(curbp);         /* buffer.c: what C-x k shows */

	if (key_return != NULL) {
		/*
		 * Every key goes to the Lisp keymap first, so scripts
		 * can bind any key; the C binding runs when Lisp has
		 * none.  (Lisp may read keys itself, which changes
		 * key_return: take the function first.)
		 */
		void (*func)(void) = key_return->func;
		whatKey = key_return->key_name;
		if (!call_lisp_event("key", whatKey))
			func();
	} else {
		mark_active = 0;    /* typing ends the selection */
		/*
		 * if first char of input is a control char then
		 * key is not bound, except TAB and NEWLINE
		 */
		if (*input > 31 || *input == 0x0A || *input == 0x0D || *input == 0x09) {
			/*
			 * Lisp may take over a printable ASCII key, TAB or
			 * RET: indentation, electric characters
			 */
			char key[2];
			key[0] = (char) *input;
			key[1] = '\0';
			if (*input >= 128) {
				/*
				 * A character beyond ASCII is typed by the C core,
				 * but the scripts still mark the start of a command
				 * for undo (core.scm, "typed").  Without it, ω typed
				 * after C-x o joined the undo group of the C-x o, and
				 * C-/ put point back where it was in the other window,
				 * inside a character (tests/fuzz-editor.sh, 21
				 * November 2026).
				 */
				call_lisp_event("typed", key);
				insert();
			} else if (!call_lisp_event("self-insert", key))
				insert();
		}
		else
			msg(str_not_bound);
	}

	/* as in Emacs, changing the text deactivates the region */
	if (curbp != before_bp || document_size(curbp) != before_size)
		mark_active = 0;

	buffer_used(curbp);
	/* debug_stats("main loop:"); */
	match_parens();
}

/*
 * Entry point, called from SBCL (see lisp/sbemacs.lisp) after the Lisp
 * side has installed its hooks with fe_set_hooks() and loaded the user's
 * init file.
 */
int fe_main(int argc, char **argv)
{
	static char load_failed[TEMPBUF];       /* why the file was not read */
	int i;
	/* Find basename. */
	prog_name = *argv;
	i = strlen(prog_name);
	while (0 <= i && prog_name[i] != '\\' && prog_name[i] != '/')
		--i;
	prog_name += i+1;

	setlocale(LC_ALL, "") ; /* required for 3,4 byte UTF8 chars */

	{
		/*
		 * The mouse is on; "-" as the last argument turns it off in
		 * a terminal (where it takes over the terminal's own text
		 * selection).  "+" is accepted for FemtoEmacs compatibility.
		 */
		int mouse = 1;
		if (argc >= 2 && strcmp(argv[argc - 1], "-") == 0) {
			mouse = 0;
			argc--;
		} else if (argc >= 2 && strcmp(argv[argc - 1], "+") == 0) {
			argc--;
		}
		if (!screen_init(mouse)) {
			fprintf(stderr, f_initscr, prog_name);
			return EXIT_FAIL;
		}
	}

	init_colors();
	face_on(ID_COLOR_SYMBOL);

	if (argc > 1) {
		char bname[NBUFN];
		char fname[NAME_MAX + 1];
		/* Save filename irregardless of load() success. */
		safe_strncpy(fname, argv[1], NAME_MAX);
#ifdef __CYGWIN__
		(void)windows_path_to_posix(fname, sizeof fname);
#endif
		make_buffer_name(bname, fname);
		curbp = find_buffer(bname, TRUE);
		if (shard_wanted(fname))         /* shard.c: too large to hold */
			(void)shard_open(curbp, fname);
		else {
			struct stat there;
			if (!insert_file(fname, FALSE) && stat(fname, &there) == 0)
				safe_strncpy(load_failed, msgline, sizeof load_failed - 1);   /* said after the startup message */
			record_change(curbp, 'r', 0, NULL, 0);  /* the file as read: no history */
		}
		strcpy(curbp->b_fname, fname);
	} else {
		curbp = find_buffer(str_scratch, TRUE);
	}

	wheadp = curwp = new_window();
	one_window(curwp);
	associate_b2w(curbp, curwp);

	beginning_of_buffer();
	undoset();
	check_mode = getenv("CHEZWEB_CHECK") && *getenv("CHEZWEB_CHECK") == '1';
	call_lisp_event("startup", "");
	if (load_failed[0]) msg("%s", load_failed);   /* a file there but not read (gap.c) */
	autosave_visited(curbp);        /* backup.c: newer work kept?  After the
	                                   startup message, which would hide it */
	key_map = keymap;
	match_parens();         /* the parens at the cursor before the first key */

	if (getenv("CHEZ_TESTER_AUTORUN")) { chez_tester(); chez_tester_poll(); }

	while (!done) {

		if (backdoor_on) backdoor_refresh();
		update_display();
		if (backdoor_on) backdoor_shown();
		if (check_mode) editor_check(1);        /* check.c: CHEZWEB_CHECK=1 */
		if (term_takes_keys(curbp)) {   /* terminal.c: the keys are the shell's */
			editor_idle_wait = 1;
			term_take_key();
			editor_idle_wait = 0;
			continue;
		}
		editor_idle_wait = 1;
		input = get_key(key_map, &key_return);
		editor_idle_wait = 0;
		if (backdoor_on) backdoor_key(input, key_return);
        { extern int chezweb_poll(void); chezweb_poll(); }
		if (key_return && key_return->func == editor_mouse_event &&
		    (mouse_button & 32) && (mouse_button & 3) == 3) {
			editor_mouse_event();
		} else {
			clear_button_hover();
			editor_dispatch_key();
		}
		autosave_key();
		if (check_mode) editor_check(0);
		sim_check_disk();                       /* simulated disk invariants */
		if (backdoor_on) backdoor_commanded();
		chez_tester_poll();
	}

	if (scrap != NULL)
		free(scrap);

	screen_end();

	return (EXIT_OK);
}

void fatal(char *m)
{
	if (screen_active()) {
		screen_end();
		putchar('\n');
	}
	fprintf(stderr, m, prog_name);
	if (m == f_ok)
		exit(EXIT_OK);
	if (m == f_error)
		exit(EXIT_ERROR);
	if (m == f_usage)
		exit(EXIT_USAGE);
	exit(EXIT_FAIL);
}

void msg(char *m, ...)
{
	va_list args;
	va_start(args, m);
	(void) vsnprintf(msgline, TEMPBUF, m, args);
	va_end(args);
	msgflag = TRUE;
}

void debug(char *format, ...)
{
	char buffer[256];
	va_list args;
	va_start (args, format);

	static FILE *debug_fp = NULL;

	if (debug_fp == NULL) {
		debug_fp = fopen("debug.out","w");
	}

	vsnprintf (buffer, sizeof(buffer), format, args);
	va_end(args);

	fprintf(debug_fp,"%s", buffer);
	fflush(debug_fp);
}

void debug_stats(char *s) {
	debug("%s bsz=%d p=%d m=%d gap=%d egap=%d\n", s, curbp->b_ebuf - curbp->b_buf, curbp->b_point, curbp->b_mark, curbp->b_gap - curbp->b_buf, curbp->b_egap - curbp->b_buf);
}
