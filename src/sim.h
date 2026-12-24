/* sim.h -- the simulated world of deterministic simulation testing (sim.c) */
#ifndef SIM_H
#define SIM_H
#define SIM_RESIZE (-2)                 /* sim_getch: the window changed size */
extern int sim_active(void);            /* $CHEZWEB_SIM_KEYS is set */
extern long long fe_now_ms(void);       /* ms: the simulated clock, or the real one */
extern int sim_getch(int *rows, int *cols);
extern int sim_key_waiting(int ms);
extern int sim_read_keys(unsigned char *buf, int max);
#include <stdio.h>
#include <stddef.h>
/* the disk: plain calls, or calls that fail now and then ($CHEZWEB_SIM_DISK) */
extern int sim_disk(void);
extern int fe_fault(const char *call, int err);
extern int fe_open(const char *path, int flags, int mode);
extern long fe_write(int fd, const void *buf, size_t n);
extern int fe_close(int fd);
extern int fe_rename(const char *from, const char *to);
extern int fe_link(const char *from, const char *to);
extern FILE *fe_fopen(const char *path, const char *mode);
extern size_t fe_fwrite(const void *b, size_t size, size_t n, FILE *f);
extern size_t fe_fread(void *b, size_t size, size_t n, FILE *f);
extern int fe_fclose(FILE *f);
/* the checks (buffer_t: header.h) */
struct buffer_t;
extern char *sim_snapshot(const char *path, long *len);
extern void sim_file_check(struct buffer_t *bp, const char *path, const char *what,
                           char *old, long oldlen, int ok, int was_modified);
extern void sim_check_disk(void);
/* another program changes the files */
extern void sim_asked(void);            /* "changed on disk; save over it?" was asked */
extern int sim_questions(void);
extern int sim_foreign(const char *path);
extern void sim_file_read(const char *path);
extern void sim_save_asked_check(struct buffer_t *bp, const char *fn, int foreign, int questions, int ok);
#endif
