/*
 * header.h, Femto Emacs, Hugh Barney, 2016
 * Derived from: Anthony's Editor January 93, (Public Domain 1991, 1993 by Anthony Howe)
 */

#include <locale.h>
#include <stdlib.h>
#include <stdarg.h>
#include <assert.h>
#include "screen.h"
#include <stdio.h>
#include <sys/types.h>
#include <ctype.h>
#include <limits.h>
#include <string.h>
#ifndef _WIN32
#include <unistd.h>
#endif

#ifndef NAME_MAX
#define NAME_MAX 255
#endif

#ifndef TRUE
#define TRUE  1
#define FALSE 0
#endif

/* VERSION: the machine version (packages, the Mac app), then the
   name people see: 1.42-5 is five bugs before 1.42.  Shown
   1.42-5 1.42-4 1.42-3 1.42-2 1.42 are machine 1.41.1 1.41.2
   1.41.3 1.41.4 1.42.  A fourth part is a patch: 1.41.3.2 is shown
   1.42-3.2, patch 2 of 1.42-3.  From 24 December 2026 the count starts
   again: 1.41.5 1.41.6 1.41.7 1.41.8 1.41.9 1.42 are shown 1.42-5
   1.42-4 1.42-3 1.42-2 1.42-1 1.42.  C-x v reads the parentheses. */
#define VERSION	 "Chezweb 1.41.6 (1.42-4), compiled Scheme, Public Domain"
#define EXIT_OK         0               /* Success */
#define EXIT_ERROR      1               /* Unknown error. */
#define EXIT_USAGE      2               /* Usage */
#define EXIT_FAIL       3               /* Known failure. */
#define MSGLINE         (screen_rows()-1)
#define NOMARK          -1
#define NOPAREN         -1
#define CHUNK           8096L
#define K_BUFFER_LENGTH 256
#define TEMPBUF         512
#define STRBUF_L        256
#define STRBUF_M        64
#define STRBUF_S        16
#define NBUFN           17              /* size of buffer name 16 chars + null terminator */
#define LISP_IN_OUT     8192
#define MIN_GAP_EXPAND  512
#define FWD_SEARCH      1
#define REV_SEARCH      2
#define TEMPFILE        "/tmp/feXXXXXX"

#define ID_COLOR_SYMBOL    1
#define ID_COLOR_MODELINE  2
#define ID_COLOR_BRACE     3
#define ID_COLOR_KEYWORD   4
#define ID_COLOR_ALPHA     5
#define ID_COLOR_DIGITS    6
#define ID_COLOR_COMMENTS  7
#define ID_COLOR_BLOCK     8
#define ID_COLOR_STRING    9
#define ID_COLOR_REGION    10
#define ID_COLOR_HEADING   11      /* prose: Markdown headings ... */
#define ID_COLOR_EMPHASIS  12
#define ID_COLOR_STRONG    13
#define ID_COLOR_LINK      14
#define ID_COLOR_MENU      15      /* the buttons of the mode line menu */
#define ID_COLOR_MENU_PRESSED 16   /* a button while it is clicked */
#define ID_COLOR_TERM0     17      /* terminal.c: the 16 ANSI colours, 17-32 */
#define ID_COLOR_TERM_REVERSE 33   /*   and reverse video */
#define ID_COLOR_TERM_CURSOR 34    /*   the cursor, drawn by the editor */
#define ID_COLOR_STRIKE    35      /* prose: ~~struck text~~ */
#define ID_COLOR_GRAMMAR   36      /* grammar.scm: a sentence RASP rejected */
#define ID_COLOR_GRAMMAR_NODE 37   /*   and the words of a part of its tree */
#define ID_COLOR_TERM_POOL 38      /* terminal.c: faces made for the colour pairs */
#define ID_COLOR_LAST      127     /*   programs use (backgrounds, 256 colours) */
extern void term_face(int id, long fg, long bg, int attr);   /* interface.c */

/* undo types, in matched pairs */
#define UNDO_T_NONE        0
#define UNDO_T_INSERT      1
#define UNDO_T_BACKSPACE   2
#define UNDO_T_KILL        3
#define UNDO_T_YANK        4
#define UNDO_T_DELETE      5
#define UNDO_T_INSAT       6

#define STR_T_INSERT       "INSERT"
#define STR_T_BACKSP       "BACKSP"
#define STR_T_KILL         "KILL  "
#define STR_T_YANK         "YANK  "
#define STR_T_DELETE       "DELETE"
#define STR_T_INSAT        "INSAT "
#define STR_T_NONE         "NONE  "

#define ZERO_STRING(X) X[0]='\0';

typedef unsigned char char_t;
typedef long point_t;
#define FEMTO_POINT_T      1

typedef enum {
	B_MODIFIED = 0x01,
	B_OVERWRITE = 0x02,		/* overwite mode */
	B_SPECIAL = 0x04,		/* is a special buffer name of form '*name*' */
	B_UNDO = 0x08,                  /* undo mode */
	B_READONLY = 0x10,              /* read-only: M-x read-only, C-x C-q */
} buffer_flags_t;

typedef struct string_list_t
{
	struct string_list_t *next;
	char *string;
} string_list_t;

typedef struct keymap_t {
	char *key_name;			/* the name of the key, for exmaple 'C-x a' */
	char *key_desc;                 /* name of bound function */
	char *key_bytes;		/* the string of bytes when this key is pressed */
	void (*func)(void);
} keymap_t;

typedef struct command_t {
        char *name;
	void (*func)(void);
} command_t;

/* old undo structure will be deprecated soon */
typedef struct undo_t {
	point_t u_point;
	point_t u_gap;
	point_t u_egap;
	char u_flags;
} undo_t;



typedef struct fold_t { point_t a, b; } fold_t;   /* fold.c: [a, b] hidden */

typedef struct buffer_t
{
	struct buffer_t *b_next;  /* Link to next buffer_t */
	point_t b_mark;	     	  /* the mark */
	point_t b_point;          /* the point */
	point_t b_paren;          /* the paren matching b_paren_at, or NOPAREN */
	point_t b_paren_at;       /* the paren near the point that b_paren matches */
	point_t b_cpoint;         /* the original current point, used for mutliple window displaying */
	point_t b_page;           /* start of page */
	point_t b_epage;          /* end of page */
	int b_cnt;                /* count of windows referencing this buffer */
	int b_size;               /* current size of text being edited (not including gap) */
	int b_psize;              /* previous size */
	char_t *b_buf;            /* start of buffer */
	char_t *b_ebuf;           /* end of buffer */
	char_t *b_gap;            /* start of gap */
	char_t *b_egap;           /* end of gap */
	int b_row;                /* cursor row */
	int b_col;                /* cursor col */
	char b_fname[NAME_MAX + 1]; /* filename */
	char b_bname[NBUFN];      /* buffer name */
	int b_read_mode, b_read_visual, b_read_pending;
	unsigned b_read_count;
	buffer_flags_t b_flags;   /* buffer flags */
	undo_t b_ubuf;            /* undoset */
	long b_id;                /* unique, never reused: undo history is kept by id */
	int b_narrowed;           /* narrow.c: only a part is shown and edited */
	point_t b_narrow_start;   /*   its first byte */
	point_t b_narrow_tail;    /*   the bytes after its end */
	fold_t *b_folds;          /* fold.c: Org's folded headings */
	int b_nfolds, b_capfolds;
	unsigned long b_changes;  /* text, folds or narrowing changed (counted) */
	unsigned long b_drawn;    /*   b_changes when b_epage was last drawn */
	unsigned long b_used;     /* when it was last the buffer of a key (buffer.c) */
	int b_disk;               /* its file as last read or written (gap.c): 0 unknown, */
	long long b_disk_time;    /*   1 there (mtime in ns, size), 2 absent */
	long long b_disk_size;
	struct shard_t *b_shard;  /* shard.c: a file too large to hold, or NULL */
	char b_shard_label[24];   /*   " [3/41]" in the mode line */
	long b_line_base;         /*   lines of the file before this shard */
	int b_backed_up;          /* backup.c: its file was backed up this session */
	unsigned long b_autosaved;/*   b_changes when last auto-saved */
	int b_autosave_warned;    /*   told it is not auto-saved (too large, shards) */
} buffer_t;

typedef struct window_t
{
	struct window_t *w_next;   /* Next window */
	struct buffer_t *w_bufp;   /* Buffer displayed in window */
	struct buffer_t *w_hijack; /* holds the buffer association for a hijacked window */
	point_t w_point;
	point_t w_mark;
	point_t w_page;
	point_t w_epage;
	char w_top;	    /* origin 0 top row of window */
	char w_rows;        /* no. of rows of text in window */
	int w_row;          /* cursor row */
	int w_col;          /* cursor col */
	int w_update;
	char w_name[STRBUF_S];
} window_t;

extern buffer_t *curbp;			/* current buffer */
extern buffer_t *bheadp;		/* head of list of buffers */
extern window_t *curwp;
extern window_t *wheadp;

/*
 * Some compilers define size_t as a unsigned 16 bit number while
 * point_t and off_t might be defined as a signed 32 bit number.  
 * malloc(), realloc(), fread(), and fwrite() take size_t parameters,
 * which means there will be some size limits because size_t is too
 * small of a type.
 */
#define MAX_SIZE_T      ((unsigned long) (size_t) ~0)

extern int done;                /* Quit flag. */
extern int msgflag;             /* True if msgline should be displayed. */
extern int global_undo_mode;    /* True if we are undo mode is allowed by default */
extern point_t nscrap;          /* Length of scrap buffer. */
extern char_t *scrap;           /* Allocated scrap buffer. */
extern char_t *input;
extern char msgline[];          /* Message line input/output buffer. */
extern char response_buf[];     /* Temporary buffer. */
extern char searchtext[];
extern char replace[];
extern char lisp_query[];
extern char *prog_name;         /* Name used to invoke editor. */
extern keymap_t *key_map;       /* Command key mappings. */
extern keymap_t keymap[];
extern keymap_t *key_return;    /* Command key return */
extern command_t commands[];

/* fatal() messages. */
extern char *f_ok;              /* EXIT_OK */
extern char *f_error;           /* EXIT_ERROR */
extern char *f_usage;           /* EXIT_USAGE */
extern char *f_initscr;         /* EXIT_FAILURE ... */
extern char *f_alloc;

/* Messages. */
extern char *m_ok;
extern char *m_version;
extern char *m_alloc;
extern char *m_toobig;
extern char *m_empty;
extern char *m_stat;
extern char *m_open;
extern char *m_close;
extern char *m_read;
extern char *m_write;
extern char *m_copied;
extern char *m_cut;
extern char *m_badname;
extern char *m_saved;
extern char *m_loaded;
extern char *m_newfile;
extern char *m_line;
extern char *m_lnot_found;
extern char *m_replace;
extern char *m_with;
extern char *m_sprompt;
extern char *m_qreplace;
extern char *m_rephelp;
extern char *m_goto;
extern char *str_mark;
extern char *m_nomark;
extern char *m_noregion;
extern char *str_pos;
extern char *str_endpos;
extern char *str_not_bound;
extern char *str_help_buf;
extern char *str_completions;
extern char *str_apropos;
extern char *str_exec_command;


/* Prompts */
extern char *str_notsaved;
extern char *str_modified_buffers;
extern char *str_read;
extern char *str_insert_file;
extern char *str_write;
extern char *str_yes;
extern char *str_no;
extern char *str_scratch;
extern char *str_output;
extern char *str_shell_cmd;
extern char *str_buffers;
extern char *str_clip_too_big;

extern void free_string_list(string_list_t *);
extern string_list_t *match_functions(const char *);
extern void apropos_command(void);
extern void list_bindings(void);
extern void fatal(char *);
extern char *get_file_extension(char *);
extern void display_char(buffer_t *, char_t *);
extern void display(window_t *, int);
extern int utf8_size(char_t);
/* width.c: the columns a character takes (0 combining, 2 wide, else 1) */
extern int char_width(unsigned long);
extern int fe_char_width(long);
extern unsigned long code_point_at(buffer_t *, point_t);
extern int prev_utf8_char_size(void);
extern void display_utf8(buffer_t *, char_t, int);
extern void dispmsg(void);
extern void modeline(window_t *);
extern point_t lnstart(buffer_t *, point_t);
extern point_t lncolumn(buffer_t *, point_t, int);
extern int point_column(buffer_t *);
extern point_t segstart(buffer_t *, point_t, point_t);
extern point_t segnext(buffer_t *, point_t, point_t);
extern point_t upup(buffer_t *, point_t);
extern point_t dndn(buffer_t *, point_t);
extern char_t *get_key(keymap_t *, keymap_t **);
extern char *fe_get_input_key(void);
extern int growgap(buffer_t *, point_t);
extern point_t movegap(buffer_t *, point_t);
extern point_t pos(buffer_t *, char_t *);
extern char_t *ptr(buffer_t *, point_t);
extern int accent_at(buffer_t *, point_t);  /* display.c */
extern int cluster_boundary(buffer_t *, point_t);  /* display.c */
extern int screen_clusters;      /* display.c: the front end draws emoji sequences in two cells */
extern int utf8_fix;             /* command.c: M-x toggle-utf8-fix */
extern int check_mode;           /* check.c: CHEZWEB_CHECK=1, the invariants after every key */
extern void editor_check(int shown);
extern void meters_tick(void);   /* meters.c: $CHEZWEB_METERS_MS */
extern int posix_file(char *);
extern int save_buffer(buffer_t *,char *);
extern void buffer_remember_disk(buffer_t *, const char *);
extern int load_file(char *);
extern int insert_file(char *, int);
/* backup.c: the safe save, backups and auto-save */
extern int save_file_safely(buffer_t *, const char *);
extern void autosave_key(void);
extern int autosave_idle(void);
extern int autosave_unprotected(buffer_t *);
/* sexp.c: Lisp expressions, read as Lisp (strings, comments, #\( ...) */
extern int sexp_lisp_buffer(buffer_t *);
extern int sexp_match_paren(buffer_t *, long, long *);
extern void sexp_changed(buffer_t *, long), sexp_buffer_gone(buffer_t *);
extern long fe_scan_sexp(long, long);
extern void autosave_saved(buffer_t *), autosave_visited(buffer_t *);
extern void recover_file(void), delete_old_backups(void), delete_auto_saves(void);
extern void append_string(buffer_t *, char *);
extern void undoset(void);
extern void backsp(void);
extern void set_mark(void);
extern void unmark(void);
extern int check_region(void);
extern void copy_cut(int);
extern void delete(void);
extern void toggle_overwrite_mode(void);
extern void down(void);
extern void editor_mouse_event(void);
extern int mouse_button, mouse_col, mouse_row, mouse_release;
extern int mark_active;
extern int read_key_byte(void);
extern void kmacro_start(void);
extern void kmacro_end(void);
extern void kmacro_call(void);
extern void delete_window(void);
extern void enlarge_window(void);
extern void recenter(void);
extern int window_position(window_t *, int, int);
extern int line_number(buffer_t *, point_t);
extern void insert(void);
extern void paste(void);
extern void paste_bracketed(void);
extern void key_bulk(int on);
extern void set_scrap_len(unsigned char *ptr, point_t len);
extern void insert_bytes(char *str, int len);
extern void clipboard_copied_scrap(void);
/* backdoor.c: M-x backdoor-claude / backdoor-codex (B/D on the mode line) */
/* narrow.c: C-x n n, C-x n s, C-x n w */
extern point_t visible_start(buffer_t *);
extern point_t visible_end(buffer_t *);
extern void narrow_clamp(buffer_t *);
/* fold.c: hidden text (Org's TAB) */
extern int fold_hidden(buffer_t *, point_t);
extern point_t fold_skip_forward(buffer_t *, point_t);
extern point_t fold_skip_backward(buffer_t *, point_t);
extern point_t fold_end_at(buffer_t *, point_t);
extern void fold_reveal(buffer_t *, point_t);
extern void fold_change(buffer_t *, int, point_t, long);
extern void fold_free(buffer_t *);
/* terminal.c: M-x term */
extern int term_poll(void);
extern int term_takes_keys(buffer_t *);
extern void term_take_key(void);
extern int term_faces(buffer_t *, point_t, char_t *, long);
extern void term_buffer_gone(buffer_t *);
extern int term_running(void);
extern int term_state(buffer_t *);
extern int term_owns_cursor(buffer_t *);
extern int term_poll_ms(void);
extern int key_bytes_waiting(int);
extern int backdoor_on;
extern int backdoor_watch;              /* what its configuration follows */
#define BACKDOOR_PAGE  1
#define BACKDOOR_POINT 2
#define BACKDOOR_MARK  4
extern void backdoor_note(const char *, ...);
extern void backdoor_commanded(void);
extern void (*bridge_around_call)(const char *, int);   /* bridge.c */
extern void backdoor_key(char_t *, keymap_t *);
extern void backdoor_shown(void);
extern void backdoor_refresh(void);
extern void backdoor_claude(void);
extern void backdoor_codex(void);
extern void fe_backdoor_note(char *);
extern void quit(void);
extern int yesno(int);
extern void quit_ask(void);
extern void redraw(void);
extern void i_readfile(void);
extern void insertfile(void);
extern void right(void);
extern void forward_character(void);
extern void backward_character(void);
extern void version(void);
extern char *get_version_string();
extern void writefile(void);
extern void savebuffer(void);
extern void clear_buffer(void);
extern void zero_buffer(buffer_t *);
/* shard.c */
extern long shard_threshold, shard_bytes;
extern int shard_wanted(const char *);
extern int shard_open(buffer_t *, const char *);
extern void shard_free(buffer_t *);
extern int shard_current(buffer_t *);
extern int lisp_events_present(void);   /* interface.c */
#define INSERT_UNRECORDED 2   /* insert_file: changed, undo off (not reported) */
extern void record_change_unreported(buffer_t *, int, point_t, long);
extern int undo_recording;              /* undo.c: *undo-mode*, as the scripts last said */
extern int shard_others_edited(buffer_t *);
extern int shard_switch(buffer_t *, int, int);
extern int shard_save(buffer_t *, char *);
extern int shard_goto_line(int);
extern int shard_search_forward(const char *);
extern void shard_next(void), shard_previous(void), shard_goto(void), find_file_shards(void);
extern void shard_first(void), shard_last(void);
extern point_t document_size(buffer_t *);
extern int buffer_is_empty(buffer_t *);
extern void debug(char *, ...);
extern void log_debug_message(char *, ...);
extern void debug_stats(char *);
extern void showpos(void);
extern void killtoeol(void);
extern void i_gotoline(void);
extern void i_describe_key(void);
extern void goto_line(int);
extern void search(void);
extern void query_replace(void);
extern point_t line_to_point(int);
extern void update_search_prompt(char *, char *);
extern void display_search_result(point_t, int, char *, char *);
extern void move_to_search_result(point_t);
extern buffer_t* find_buffer(char *, int);
extern buffer_t *find_buffer_by_fname(char *);
extern void add_mode(buffer_t *, buffer_flags_t);
extern void delete_mode(buffer_t *, buffer_flags_t);
extern void buffer_init(buffer_t *);
extern int delete_buffer(buffer_t *);
extern void next_buffer(void);
extern void buffer_used(buffer_t *);
extern void show_other_buffer(buffer_t *);
extern void previous_buffer(void);
extern int count_buffers(void);
extern int count_windows(void);
extern int modified_buffers(void);
extern void killbuffer(void);
extern char* get_buffer_name(buffer_t *);
extern char* get_buffer_modeline_name(buffer_t *);
extern void get_line_stats(int *, int *);
extern void query_replace(void);
extern window_t *new_window();
extern window_t *split_current_window(void);
extern window_t *find_window(char *);
extern window_t *popup_window(char *);
extern void one_window(window_t *);
extern void free_other_windows(window_t *winp);
extern void w2b(window_t *);
extern void b2w(window_t *);
extern void b2w_all_windows(buffer_t *);
extern void mark_all_windows(void);
extern void relayout_windows(void);
extern void split_window_right(void);
extern int side_by_side(void);
extern int window_left(const window_t *);
extern int window_width(const window_t *);
extern int read_only_refuses(void);
extern void associate_b2w(buffer_t *, window_t *);
extern void disassociate_b(window_t *);
extern void hijack_window(window_t *, buffer_t *);
extern void restore_hijacked_window(window_t *);
extern int getfilename(char *, char *, int);
extern int getfilename_default(char *, char *, int);
extern int getcommand(char *, int);
extern void unread_key_bytes(const char *, int);
extern int tester_inject_key_bytes(const char *, int);
extern void scroll_window(int);
extern int select_screen_window(int, int);
#define WHEEL_ROWS 3            /* rows the text moves for a notch of the wheel */
extern int line_edit(char *, char *, int, int, int (*)(char *, int, int, int));
extern void display_prompt_and_response(char *, char *);
extern void i_shell_command(void);
extern char* get_temp_file(void);
extern void match_parens(void);
extern void match_paren_forwards(buffer_t *, char, char);
extern void match_paren_backwards(buffer_t *, char, char);
extern void call_lisp(char *, char *, int);
extern int call_lisp_event(char *, char *);
extern int menu_hit(int row, int col);
extern void fe_set_completions(char *names);
extern void menu_press(int row, int index);
extern int call_lisp_highlight(buffer_t *, point_t, char_t *, int, char_t *);
extern void init_colors(void);
extern int goto_screen_position(int, int);
extern void face_on(int);
extern int fe_main(int, char **);
extern void keyboardDefinition(void);
extern void run_kill_hook(char *);
extern void chkPar(void);
extern char *whatKey;
extern void repl(void);
extern void eval_block(void);
extern void execute_command(void);
extern void remove_control_chars(char_t *);
extern void make_buffer_name(char *, char *);
extern void make_buffer_name_uniq(char *);
extern void safe_strncpy(char *, char *, int);
extern void resize_terminal(void);
extern int match_string_position(string_list_t *, int);
extern int shortest_string_len(string_list_t *);
extern char *shortest_common_string(string_list_t *);
extern void undo_command(void);
extern void list_undos(void);
extern void list_undo_stats(void);
extern void record_change(buffer_t *, int, point_t, const char_t *, long);

/*
 * include public Femto interface functions definitions 
 */
#include "public.h"

/* Native read-only navigation; modes 0 Emacs, 1 READ, 2 copy-only Vim. */
extern void fe_read_mode(int);
extern int fe_read_state(char *);
extern int fe_read_key(char *);
extern int read_mode_event(const char *, const char *);

/* Visible bounded tester, scheduled outside Scheme callbacks. */
extern void chez_tester(void);
void run_tester(void);
extern void chez_tester_poll(void);
extern void editor_dispatch_key(void);
extern int tester_can_inject(void);
extern void note_runtime_failure(void);
extern unsigned long runtime_failure_serial(void);

extern int chez_tester_clipboard_isolated(void);

/* Windows integration retained across the 1.27 source merge. */
extern keymap_t idle_key;
extern int read_nonmouse_key_byte(void);
extern void clear_button_hover(void);
#ifdef __CYGWIN__
extern int windows_path_to_posix(char *, size_t);
#endif
