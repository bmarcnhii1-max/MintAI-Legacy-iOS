/* SPDX-License-Identifier: GPL-3.0-only */
#include "ContainerPolicy.h"
#include <string.h>
#include <stddef.h>
static const char *normal(const char *s){return !strncmp(s,"/private/var/",13)?s+8:s;}
static const char *afterID(const char *s,const char *base){
 size_t n=strlen(base);if(strncmp(s,base,n))return 0;s+=n;
 for(unsigned i=0;i<36;i++){char c=*s++;if(i==8||i==13||i==18||i==23){if(c!='-')return 0;}else if(!((c>='0'&&c<='9')||(c>='a'&&c<='f')||(c>='A'&&c<='F'))) return 0;}
 return s;
}
int YCAllowsContainer(const char *home,const char *exe){
 if(!home||!exe)return 0;
 home=normal(home);exe=normal(exe);
 const char *suffix="/YokoCompanion.app/YokoCompanion",*p=afterID(home,"/var/mobile/Applications/");
 if(p&&!*p){size_t n=strlen(home);return !strncmp(exe,home,n)&&!strcmp(exe+n,suffix);}
 p=afterID(home,"/var/mobile/Containers/Data/Application/"); if(!p||*p)return 0;
 p=afterID(exe,"/var/mobile/Containers/Bundle/Application/");if(!p)p=afterID(exe,"/var/containers/Bundle/Application/");
 return p&&!strcmp(p,suffix);
}
