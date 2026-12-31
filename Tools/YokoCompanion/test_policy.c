#include "ContainerPolicy.h"
#include <assert.h>
#define U "01234567-89AB-CDEF-0123-456789ABCDEF"
#define V "01234567-89AB-CDEF-0123-456789ABCDE0"
#define OLD "/var/mobile/Applications/"
#define DATA "/var/mobile/Containers/Data/Application/"
#define B "/var/containers/Bundle/Application/"
#define APP "/YokoCompanion.app/YokoCompanion"
int main(void){
 assert(YCAllowsContainer(OLD U,OLD U APP));
 assert(!YCAllowsContainer(OLD U,OLD V APP));
 assert(YCAllowsContainer(DATA U,"/private" B V APP));
 assert(YCAllowsContainer("/private" DATA U,"/var/mobile/Containers/Bundle/Application/" V APP));
 assert(!YCAllowsContainer("/var/mobile", B U APP));
 assert(!YCAllowsContainer(DATA U,"/Applications" APP));
 assert(!YCAllowsContainer(DATA U,"/var/jb/Applications" APP));
 assert(!YCAllowsContainer(DATA U "/Library",B U APP));
 assert(!YCAllowsContainer(DATA "oops",B U APP));
 assert(!YCAllowsContainer(DATA U,B U "/MintAI.app/MintAI"));
 assert(!YCAllowsContainer(DATA U,B U APP ".extra"));
 assert(!YCAllowsContainer(0,0));
 return 0;
}
