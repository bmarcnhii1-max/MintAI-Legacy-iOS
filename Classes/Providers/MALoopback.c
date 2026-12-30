// MintAI OAuth fork • GPL-3.0
#include "MALoopback.h"
#include <arpa/inet.h>
#include <netinet/in.h>
#include <sys/select.h>
#include <sys/socket.h>
#include <sys/time.h>
#include <fcntl.h>
#include <errno.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>
#include <unistd.h>
static double now(void){struct timeval t;gettimeofday(&t,0);return t.tv_sec+t.tv_usec/1e6;}
static int readable(int fd,double end){for(;;){double d=end-now();if(d<=0||fd<0||fd>=FD_SETSIZE)return 0;struct timeval t={(long)d,(long)((d-(long)d)*1e6)};fd_set f;FD_ZERO(&f);FD_SET(fd,&f);int r=select(fd+1,&f,0,0,&t);if(r<0&&errno==EINTR)continue;return r>0;}}
int MAListenLocal(uint16_t *port){int s=socket(AF_INET,SOCK_STREAM,0);if(s<0)return -1;struct sockaddr_in a;memset(&a,0,sizeof a);
#ifdef __APPLE__
a.sin_len=sizeof a;
#endif
a.sin_family=AF_INET;a.sin_addr.s_addr=htonl(INADDR_LOOPBACK);socklen_t n=sizeof a;if(s>=FD_SETSIZE||bind(s,(struct sockaddr*)&a,n)||listen(s,4)||getsockname(s,(struct sockaddr*)&a,&n)){close(s);return -1;}*port=ntohs(a.sin_port);return s;}
static int waitForRequest(int fd,uint16_t port,double seconds,MAQueryHandler acceptQuery,void *ctx,int probe){
 int probeStarted=0;double end=now()+seconds;char expected[40];snprintf(expected,sizeof expected,"127.0.0.1:%u",port);
 while(readable(fd,end)){int c=accept(fd,NULL,NULL);if(c<0){if(errno==EINTR)continue;return 0;}
#ifdef SO_NOSIGPIPE
 int one=1;setsockopt(c,SOL_SOCKET,SO_NOSIGPIPE,&one,sizeof one);
#endif
 char b[8193];size_t n=0;int ok=0;double clientEnd=now()+1.5;if(clientEnd>end)clientEnd=end;
 b[0]=0;while(n<sizeof(b)-1&&readable(c,clientEnd)){ssize_t x=recv(c,b+n,sizeof(b)-1-n,0);if(x<=0||memchr(b+n,0,(size_t)x))break;n+=(size_t)x;b[n]=0;if(strstr(b,"\r\n\r\n"))break;}
 const char *probeReturn="GET /mintai/yozora-return?";
 int returning=probe&&probeStarted&&!strncmp(b,probeReturn,strlen(probeReturn));
 const char *prefix=!probe?"GET /auth/callback?":returning?probeReturn:"GET /mintai/yozora-test?";
 size_t prefixLen=strlen(prefix);char *e=strstr(b,"\r\n"),*all=strstr(b,"\r\n\r\n");
 if(e&&all&&!strncmp(b,prefix,prefixLen)){*e=0;char *query=b+prefixLen,*v=strchr(query,' ');if(v&&v!=query&&(!strcmp(v," HTTP/1.1")||!strcmp(v," HTTP/1.0"))){*v=0;int hosts=0,match=0;
 for(char *p=e+2;p<all;){char *q=strstr(p,"\r\n");if(!q)break;*q=0;if(!strncasecmp(p,"Host:",5)){char *h=p+5;while(*h==' '||*h=='\t')++h;hosts++;match=!strcmp(h,expected);}p=q+2;}
 if(hosts==1&&match)ok=acceptQuery(query,ctx);}}
 int redirect=ok&&probe&&!returning;
 char location[140]="";
 if(redirect)snprintf(location,sizeof location,"Location: /mintai/yozora-return?%s\r\n",(const char *)ctx);
 const char *reply=redirect?"HTTP/1.1 302 Found\r\n":ok?"HTTP/1.1 200 OK\r\n":"HTTP/1.1 400 Bad Request\r\n";const char *body=redirect?"Follow the local redirect.":ok?(probe?"PASS: local navigation only. Return to MintAI OAuth.":"Return to MintAI OAuth."):"Invalid local callback.";char out[420];int len=snprintf(out,sizeof out,"%s%sConnection: close\r\nCache-Control: no-store\r\nReferrer-Policy: no-referrer\r\nContent-Type: text/plain\r\nContent-Length: %zu\r\n\r\n%s",reply,location,strlen(body),body);
#ifdef MSG_NOSIGNAL
 send(c,out,(size_t)len,MSG_NOSIGNAL);
#else
 send(c,out,(size_t)len,0);
#endif
 close(c);if(redirect){probeStarted=1;continue;}if(ok)return 1;
 }return 0;}

int MAWaitForCallback(int fd,uint16_t port,double seconds,MAQueryHandler acceptQuery,void *ctx){
 return waitForRequest(fd,port,seconds,acceptQuery,ctx,0);
}
static int exactQuery(const char *query,void *context){return !strcmp(query,(const char *)context);}
int MAWaitForYozoraProbe(int fd,uint16_t port,double seconds,const char *state){
 if(!state||strlen(state)!=43||strspn(state,"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_")!=43)return 0;
 char expected[50];snprintf(expected,sizeof expected,"state=%s",state);
 return waitForRequest(fd,port,seconds,exactQuery,expected,1);
}
