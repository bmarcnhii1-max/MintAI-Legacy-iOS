/* SPDX-License-Identifier: GPL-3.0-only
 * Neutral diagnostic UI; never enters provider login or handles credentials.
 */
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <dlfcn.h>
#import <stdlib.h>
#import <unistd.h>
#import <dispatch/dispatch.h>
#import "Probe.h"
#import "YKWebView.h"
#import "ContainerPolicy.h"

static NSString * const AppID=@"org.mintai.yokocompanion";
static NSString * const LocalBase=@"https://companion.invalid/local-status";
static NSString *Canon(NSString *p) { return [[p stringByStandardizingPath] stringByResolvingSymlinksInPath]; }
static BOOL OwnContainer(void) {
 const char *env=getenv("HOME");
 if(!env||!*env||getuid()==0 || ![[[NSBundle mainBundle] bundleIdentifier] isEqual:AppID])return NO;
 NSString *home=Canon(NSHomeDirectory()),*envHome=Canon([NSString stringWithUTF8String:env]),*exe=Canon([[NSBundle mainBundle] executablePath]);
 if(![home isEqual:envHome]||!YCAllowsContainer(home.fileSystemRepresentation,exe.fileSystemRepresentation))return NO;
 for(NSString *rel in @[@"Documents",@"Documents/Yoko",@"Documents/Yoko/profile",@"Library",@"Library/Caches",@"Library/Caches/com.sqmrak.yoko"]){
   NSString *path=[home stringByAppendingPathComponent:rel];if(![Canon(path) isEqual:path])return NO;
 }
 return YES;
}
static UILabel *Label(NSString *s,UIFont *font,UIColor *color) {
 UILabel *l=[[UILabel alloc] initWithFrame:CGRectZero];l.text=s;l.font=font;l.textColor=color;l.backgroundColor=[UIColor clearColor];l.numberOfLines=0;return l;
}
@interface YCController:UIViewController<YKWebViewDelegate>
@end
@implementation YCController {
 UILabel *_title,*_status,*_origin; NSArray *_buttons; YKWebView *_page;
 Class _sdkClass; BOOL _attempted,_busy; NSUInteger _generation; NSInteger _mode;
}
- (void)loadView{
 self.view=[[UIView alloc]initWithFrame:[[UIScreen mainScreen]applicationFrame]];
 self.view.backgroundColor=[UIColor colorWithRed:.065 green:.09 blue:.14 alpha:1];
 _title=Label(@"Yoko Companion · 0.3",[UIFont boldSystemFontOfSize:22],[UIColor whiteColor]);
 _origin=Label(@"SDK 1.4.0 stable · отдельное приложение",[UIFont systemFontOfSize:12],[UIColor colorWithRed:.56 green:.82 blue:.97 alpha:1]);
 _status=Label(@"Нейтральные тесты. Вход и ввод пароля отключены.",[UIFont systemFontOfSize:13],[UIColor whiteColor]);
 NSMutableArray *buttons=[NSMutableArray array];
 for(NSString *name in @[@"1  ·  Локальный HTML", @"2  ·  Проверка example.com", @"3  ·  Loopback callback"]){
  UIButton *b=[UIButton buttonWithType:UIButtonTypeCustom];[b setTitle:name forState:UIControlStateNormal];
  b.titleLabel.font=[UIFont boldSystemFontOfSize:15];b.backgroundColor=[UIColor colorWithRed:.15 green:.22 blue:.36 alpha:1];
  b.tag=buttons.count+1;[b addTarget:self action:@selector(test:) forControlEvents:UIControlEventTouchUpInside];
  [buttons addObject:b];[self.view addSubview:b];
 }
 _buttons=buttons;
 for(UIView *v in @[_title,_origin,_status])[self.view addSubview:v];
}
- (void)viewDidLayoutSubviews{
 [super viewDidLayoutSubviews];CGFloat w=self.view.bounds.size.width,h=self.view.bounds.size.height,x=12;
 _title.frame=CGRectMake(x,12,w-24,28);_origin.frame=CGRectMake(x,44,w-24,34);
 int i=0;for(UIButton *b in _buttons)b.frame=CGRectMake(x,82+38*i++,w-24,33);
 _status.frame=CGRectMake(x,198,w-24,68);_page.frame=CGRectMake(x,270,w-24,MAX(0,h-282));
}
- (void)busy:(BOOL)busy{
 _busy=busy;
 for(UIButton *b in _buttons){b.enabled=!busy;b.alpha=busy?.55:1;}
}
- (void)clearPage{
 _page.delegate=nil;[_page stopLoading];[_page removeFromSuperview];_page=nil;
}
- (void)finish:(NSString *)status show:(BOOL)show{
 _status.text=status;_page.hidden=!show;[self busy:NO];
}
- (BOOL)startSDK{
 if(_sdkClass)return YES;
 if(_attempted)return NO;
 _attempted=YES;
 if(!OwnContainer()){_status.text=@"Отказ: не подтверждён собственный контейнер. Установите как пользовательский IPA.";return NO;}
 NSString *bin=Canon([[[NSBundle mainBundle]bundlePath] stringByAppendingPathComponent:@"Frameworks/libyoko.dylib"]);
 if(!dlopen(bin.fileSystemRepresentation,RTLD_NOW|RTLD_LOCAL)){_status.text=@"Ошибка загрузки SDK. Проверьте архитектуру и подпись.";return NO;}
 Class cls=NSClassFromString(@"YKWebView");const char *img=cls?class_getImageName(cls):NULL;
 if(!img||![Canon([NSString stringWithUTF8String:img]) isEqual:bin]||![cls isSubclassOfClass:UIView.class]||
 ![cls respondsToSelector:@selector(startEngine)]||![cls instancesRespondToSelector:@selector(loadHTML:baseURL:)]||
 ![cls instancesRespondToSelector:@selector(loadURL:)]||![cls instancesRespondToSelector:@selector(stopLoading)]||
 ![cls instancesRespondToSelector:@selector(setDelegate:)]||![(id)cls startEngine]){
  _status.text=@"SDK не запустился. Сеть не используется.";return NO;
 }
 _sdkClass=cls;return YES;
}
- (void)test:(UIButton *)sender{
 if(_busy)return;
 [self clearPage];_generation++;_mode=sender.tag;
 if(![self startSDK])return;
 _page=[(YKWebView *)[_sdkClass alloc]initWithFrame:CGRectZero];
 if(!_page){_status.text=@"SDK не создал страницу.";return;}
 _page.delegate=self;_page.userInteractionEnabled=NO;_page.accessibilityElementsHidden=YES;_page.hidden=YES;
 [self.view addSubview:_page];[self.view setNeedsLayout];[self busy:YES];
 NSUInteger generation=_generation;
 if(_mode==1){
  NSString *doc=[[NSBundle mainBundle]pathForResource:@"Status" ofType:@"html"];
  NSData *html=doc?[NSData dataWithContentsOfFile:doc]:nil;
  if(html&&[_page loadHTML:html baseURL:[NSURL URLWithString:LocalBase]])
   [self finish:@"SDK принял локальный документ. Проверьте, что страница видна ниже." show:YES];
  else [self finish:@"Не удалось открыть локальный документ." show:NO];
 } else if(_mode==2){
  _status.text=@"Ожидаем завершения загрузки example.com…";
  if(![_page loadURL:[NSURL URLWithString:@"https://example.com/"]]){[self finish:@"SDK отказался загружать URL." show:NO];return;}
  dispatch_after(dispatch_time(DISPATCH_TIME_NOW,25*NSEC_PER_SEC),dispatch_get_main_queue(),^{
   if(self->_generation==generation&&self->_busy){[self->_page stopLoading];[self finish:@"Тайм-аут загрузки example.com." show:NO];}
  });
 } else {
  uint16_t port=0;int fd=YCProbeOpen(&port);
  if(fd<0){[self finish:@"Не удалось открыть тестовый loopback." show:NO];return;}
  NSString *token=[NSString stringWithFormat:@"%08x%08x%08x%08x",arc4random(),arc4random(),arc4random(),arc4random()];
  _status.text=@"Ожидаем локальный 302 и обратный запрос с тестовым nonce…";
  dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT,0),^{
   int ok=YCProbeRun(fd,token.UTF8String);
   dispatch_async(dispatch_get_main_queue(),^{
    if(self->_generation==generation)[self finish:ok?@"PASS: локальный 302 → callback, nonce совпал. Это не OAuth.":@"FAIL: корректный callback не получен." show:NO];
   });
  });
  NSURL *url=[NSURL URLWithString:[NSString stringWithFormat:@"http://127.0.0.1:%u/start/%@",(unsigned)port,token]];
  if(![_page loadURL:url])_status.text=@"SDK отказался открыть loopback; ждём завершения теста.";
 }
}
// The stock SDK reports the visible URL after loading, NOT a trusted TLS/committed-origin signal.
- (void)yokoView:(YKWebView *)view finishedURL:(NSURL *)url title:(NSString *)title {
 if(![NSThread isMainThread])return;
 if(view!=_page||_mode!=2)return;
 BOOL expected=[url.absoluteString isEqualToString:@"https://example.com/"]||[url.absoluteString isEqualToString:@"https://example.com"];
 [self finish:expected?@"SDK сообщил завершение example.com. TLS-статус недоступен.":@"SDK сообщил другой адрес. Страница скрыта." show:expected];
}
- (void)yokoViewFailed:(YKWebView *)view{
 if([NSThread isMainThread]&&view==_page&&_mode!=3)[self finish:@"SDK сообщил ошибку загрузки." show:NO];
}
- (void)yokoView:(YKWebView *)view receivedMessage:(NSString *)message fromURL:(NSURL *)url{
 // Do not process or log page-originated messages.
}
@end
@interface YCApp:UIResponder<UIApplicationDelegate>
@property(strong,nonatomic) UIWindow *window;
@end
@implementation YCApp
- (BOOL)application:(UIApplication*)app didFinishLaunchingWithOptions:(NSDictionary*)options{
 self.window=[[UIWindow alloc]initWithFrame:UIScreen.mainScreen.bounds];self.window.rootViewController=[YCController new];[self.window makeKeyAndVisible];return YES;
}
@end
int main(int argc,char **argv){@autoreleasepool{return UIApplicationMain(argc,argv,nil,NSStringFromClass(YCApp.class));}}
