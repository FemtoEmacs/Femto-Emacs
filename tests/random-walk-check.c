/* Linked only into the disposable instrumented editor. */
#include "header.h"
#include "random-walk-protocol.h"
#include <stdint.h>
#include <unistd.h>
extern long fuzz_history_groups(void);
extern int fe_line_number(long);
static unsigned event, rounds;
static unsigned long failures;
static unsigned char *baseline;
static size_t baseline_len;
static int out=-1;

static void fail(const char *why) {
 fprintf(stderr,"FUZZ invariant event=%u key=%s: %s\n",event,whatKey?whatKey:"text",why);
 fflush(stderr); _exit(90);
}
static void send_all(const void *p,size_t n) {
 const char *s=p; while(n){ssize_t k=write(out,s,n);if(k<=0)fail("acknowledgment pipe");s+=k;n-=(size_t)k;}
}
/* Independent strict UTF-8 decoder; return the next boundary, or fail. */
static size_t next_utf8(const unsigned char *s,size_t n,size_t i) {
 unsigned b=s[i],v;size_t k,j;
 if(b<128)return i+1;
 if(b>=0xc2&&b<=0xdf){k=2;v=b&31;}
 else if(b>=0xe0&&b<=0xef){k=3;v=b&15;}
 else if(b>=0xf0&&b<=0xf4){k=4;v=b&7;}
 else {fail("invalid UTF-8 lead");return n;}
 if(k>n-i)fail("truncated UTF-8");
 for(j=1;j<k;j++){if((s[i+j]&0xc0)!=0x80)fail("invalid continuation");v=(v<<6)|(s[i+j]&63);}
 if((k==2&&v<0x80)||(k==3&&v<0x800)||(k==4&&v<0x10000)||
    (v>=0xd800&&v<=0xdfff)||v>0x10ffff)fail("non-scalar UTF-8");
 return i+k;
}
static unsigned char *check(size_t *length) {
 buffer_t *b=curbp;
 if(!(b->b_buf<=b->b_gap&&b->b_gap<=b->b_egap&&b->b_egap<=b->b_ebuf))fail("gap pointers");
 size_t a=(size_t)(b->b_gap-b->b_buf),z=(size_t)(b->b_ebuf-b->b_egap),n=a+z;
 if(n>FUZZ_MAX_BYTES||document_size(b)!=(point_t)n)fail("logical size");
 unsigned char *s=malloc(n+1);if(!s)fail("snapshot allocation");
 memcpy(s,b->b_buf,a);memcpy(s+a,b->b_egap,z);s[n]=0;
 for(size_t i=0;i<n;)i=next_utf8(s,n,i);
 point_t positions[2]={b->b_point,b->b_mark};
 for(int j=0;j<2;j++){
  point_t p=positions[j];if(j==1&&p==NOMARK)continue;
  if(p<0||(uint64_t)p>n||(p<(point_t)n&&(s[p]&0xc0)==0x80))fail(j?"mark boundary":"point boundary");
 }
 /* Check native logical line lookup against independent offsets, in both
    directions, including the empty last line after a trailing newline. */
 size_t *starts=malloc((n+2)*sizeof *starts);if(!starts)fail("line oracle allocation");
 size_t count=1;starts[0]=0;
 for(size_t i=0;i<n;i++)if(s[i]=='\n')starts[count++]=i+1;
 for(size_t j=0;j<count;j++){
  size_t p=starts[j];if(lnstart(b,(point_t)p)!=(point_t)p||fe_line_number((long)p)!=(int)j+1)fail("forward line oracle");
 }
 for(size_t j=count;j-->0;)if(lnstart(b,(point_t)starts[j])!=(point_t)starts[j]||fe_line_number((long)starts[j])!=(int)j+1)fail("backward line oracle");
 free(starts);*length=n;return s;
}
static void invoke(const char *kind,const char *arg) {
 if(!call_lisp_event((char *)kind,(char *)arg)||runtime_failure_serial()!=failures)fail("Scheme command failure");
}
static void same(const unsigned char *a,size_t n,const unsigned char *b,size_t m,const char *why) {
 if(n!=m||memcmp(a,b,n))fail(why);
}
void fuzz_after_event(int advance) {
 if(out<0){const char *fd=getenv("CHEZWEB_FUZZ_FD");if(!fd)fail("missing test pipe");out=atoi(fd);failures=runtime_failure_serial();}
 if(advance)event++;
 if(runtime_failure_serial()!=failures)fail("runtime error during event");
 size_t n;unsigned char *s=check(&n);
 if(!baseline){baseline=malloc(n+1);if(!baseline)fail("baseline allocation");memcpy(baseline,s,n);baseline_len=n;invoke("fuzz-reset","");}
 if(advance&&event%48==0){
  invoke("fuzz-probe","");long groups=fuzz_history_groups();
  if(groups<0||groups>100)fail("unexpected history size");
  for(long i=0;i<groups;i++){invoke("key","C-_");size_t k;free(check(&k));}
  size_t k;unsigned char *b=check(&k);same(b,k,baseline,baseline_len,"undo did not restore baseline");free(b);
  for(long i=0;i<groups;i++){invoke("key","esc C-_");size_t k2;free(check(&k2));}
  b=check(&k);same(b,k,s,n,"redo did not restore edited bytes");free(b);
  invoke("fuzz-reset","");free(baseline);baseline=malloc(n+1);if(!baseline)fail("baseline allocation");memcpy(baseline,s,n);baseline_len=n;rounds++;
 }
 struct fuzz_state state={FUZZ_MAGIC,event,(uint32_t)n,rounds,curbp->b_point,curbp->b_mark};
 send_all(&state,sizeof state);send_all(s,n);free(s);
}
/* Clipboard isolation: retain the real internal scrap/kill ring, but never
   access the user's operating-system clipboard. */
void screen_set_clipboard(const char *text){(void)text;}
char *screen_get_clipboard(void){return NULL;}
