// MintAI OAuth fork • GPL-3.0. All mutable session state and UI callbacks use main queue.
#import <UIKit/UIKit.h>
#import <Security/Security.h>
#import <CommonCrypto/CommonDigest.h>
#import <sys/socket.h>
#import <unistd.h>
#import "MASIWC.h"
#import "MASIWCInternal.h"
#import "MALoopback.h"
#import "MAOAuthRefresh.h"
#import "MAHTTPClient.h"
#import <dlfcn.h>

// Build with the existing iOS 6/7 SDKs; no SafariServices symbol is linked.
// This is only a declaration of the public, documented iOS 9 APIs we dispatch.
@interface MASystemSafariAPI : UIViewController
- (instancetype)initWithURL:(NSURL *)URL;
@property(nonatomic, weak) id delegate;
@end

static Class MASystemSafariClass(void) {
 static Class browserClass;
 static dispatch_once_t once;
 dispatch_once(&once, ^{
   // No application-provided framework or path is accepted.
   void *image=dlopen("/System/Library/Frameworks/SafariServices.framework/SafariServices",RTLD_LAZY|RTLD_LOCAL);
   if(image){
     Class cls=NSClassFromString(@"SFSafariViewController");
     if([cls isSubclassOfClass:[UIViewController class]] && [cls instancesRespondToSelector:@selector(initWithURL:)] &&
        [cls instancesRespondToSelector:@selector(setDelegate:)]) browserClass=cls;
   }
 });
 return browserClass;
}

static NSString *const issuer=@"https://auth.openai.com",*const resource=@"https://api.openai.com/v1",*const tokenURL=@"https://auth.openai.com/api/accounts/oauth/token";
NSError *MASIWCError(NSString *t){return [NSError errorWithDomain:@"MintAI.OAuth" code:1 userInfo:@{NSLocalizedDescriptionKey:t}];}
static NSString *S(id o){return [o isKindOfClass:[NSString class]]?o:@"";}
static NSString *randomText(void){uint8_t bytes[32];if(SecRandomCopyBytes(kSecRandomDefault,sizeof bytes,bytes)!=errSecSuccess)return nil;return MAURL64([NSData dataWithBytes:bytes length:sizeof bytes]);}
static NSString *challenge(NSString *v){NSData *d=[v dataUsingEncoding:NSASCIIStringEncoding];uint8_t sha[CC_SHA256_DIGEST_LENGTH];CC_SHA256(d.bytes,(CC_LONG)d.length,sha);return MAURL64([NSData dataWithBytes:sha length:sizeof sha]);}
static BOOL issued(NSString *s){return [s hasPrefix:@"oaiapp_"]&&s.length>7&&s.length<=200&&[s rangeOfCharacterFromSet:[[NSCharacterSet characterSetWithCharactersInString:@"_-0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz"] invertedSet]].location==NSNotFound;}
static BOOL plan(NSString *scope){NSArray *parts=[S(scope) componentsSeparatedByString:@" "];return [parts containsObject:@"chatgpt.tokens.use.direct"]&&[parts containsObject:@"resource.invoke"];}
static BOOL bearer(NSDictionary *j){return [S(j[@"token_type"]) caseInsensitiveCompare:@"Bearer"]==NSOrderedSame&&S(j[@"access_token"]).length&&[S(j[@"access_token"]) rangeOfCharacterFromSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]].location==NSNotFound&&[j[@"expires_in"] isKindOfClass:[NSNumber class]]&&[j[@"expires_in"] doubleValue]>0;}
static void fetch(NSString *url,NSDictionary *form,void(^done)(NSDictionary *,NSError *)){
 NSMutableURLRequest *r=[NSMutableURLRequest requestWithURL:[NSURL URLWithString:url] cachePolicy:NSURLRequestReloadIgnoringLocalCacheData timeoutInterval:35];
 [r setValue:@"MintAIOAuth/1.2 (legacy iOS)" forHTTPHeaderField:@"User-Agent"];[r setValue:@"application/json" forHTTPHeaderField:@"Accept"];if(form){r.HTTPMethod=@"POST";[r setValue:@"application/x-www-form-urlencoded" forHTTPHeaderField:@"Content-Type"];r.HTTPBody=[MAFormEncode(form) dataUsingEncoding:NSUTF8StringEncoding];}
 [MAHTTPClient sendVoiceRequest:r completion:^(NSURLResponse *response,NSData *body,NSError *e){NSInteger st=[(NSHTTPURLResponse*)response statusCode];id j=body.length?[NSJSONSerialization JSONObjectWithData:body options:0 error:NULL]:@{};if(e||st!=200||![j isKindOfClass:[NSDictionary class]])done(nil,e?:MASIWCError([NSString stringWithFormat:@"OpenAI: HTTP %ld",(long)st]));else done(j,nil);}];
}
// Discover metadata via the provider's well-known origin; fail closed on endpoint changes.
static void configured(NSString *key,NSString *pinned,void(^done)(NSString *,NSError *)) {
 fetch([issuer stringByAppendingString:@"/.well-known/openid-configuration"],nil,^(NSDictionary *metadata,NSError *error){
   if(error||![metadata[@"issuer"] isEqual:issuer]||![metadata[key] isEqual:pinned]){done(nil,error?:MASIWCError(@"OpenAI's provider configuration was not recognized."));return;}done(pinned,nil);
 });
}
static int received(const char *q,void *ctx){NSMutableDictionary *p=(__bridge NSMutableDictionary *)ctx;NSDictionary *r=MAQueryPairs([NSString stringWithUTF8String:q]);if(!r||![r[@"state"] isEqual:p[@"state"]]||(!S(r[@"error"]).length&&!S(r[@"code"]).length))return 0;p[@"result"]=r;return 1;}
@implementation MASIWC {NSUInteger _attempt; int _listener; UIBackgroundTaskIdentifier _bg; NSMutableArray *_waiters; NSString *_refreshClient; MAVoidResult _finish; MASystemSafariAPI *_safariPanel;}
+ (instancetype)shared{static MASIWC *s;static dispatch_once_t once;dispatch_once(&once,^{s=[self new];});return s;}
- (instancetype)init{if((self=[super init])){_listener=-1;_bg=UIBackgroundTaskInvalid;}return self;}
- (NSDictionary *)db:(BOOL)create{OSStatus s=0;NSDictionary *db=MAReadOAuthStore(&s);if(db)return db;if(!create||s!=errSecItemNotFound)return nil;CFUUIDRef u=CFUUIDCreate(NULL);if(!u)return nil;NSString *uuid=CFBridgingRelease(CFUUIDCreateString(NULL,u));CFRelease(u);db=@{@"host":[@"urn:uuid:" stringByAppendingString:uuid.lowercaseString],@"accounts":@{}};return MAWriteOAuthStore(db)?db:nil;}
- (NSString *)selected{return S([self db:NO][@"active"]);}
- (NSArray *)accounts{NSDictionary *entries=[self db:NO][@"accounts"];NSMutableArray *a=[NSMutableArray array];for(NSString *cid in [[entries allKeys] sortedArrayUsingSelector:@selector(compare:)]){[a addObject:@{@"client_id":cid,@"email":S(entries[cid][@"email"])}];}return a;}
- (BOOL)canUsePlan{NSDictionary *d=[self db:NO];NSString *cid=S(d[@"active"]);NSDictionary *p=d[@"accounts"][cid];return plan(p[@"scope"])&&S(p[@"refresh_token"]).length;}
- (BOOL)save:(NSDictionary *)p client:(NSString *)cid select:(BOOL)select{NSMutableDictionary *db=[[self db:NO] mutableCopy];if(!db||!issued(cid))return NO;NSMutableDictionary *a=[db[@"accounts"] mutableCopy];if(!a)return NO;a[cid]=p;db[@"accounts"]=a;if(select)db[@"active"]=cid;return MAWriteOAuthStore(db);}
- (void)closeListener{if(_listener>=0){shutdown(_listener,SHUT_RDWR);close(_listener);_listener=-1;}}
+ (BOOL)hasSystemSafariPanel{return MASystemSafariClass()!=Nil;}
- (void)closeSafariPanel{
 MASystemSafariAPI *panel=_safariPanel;_safariPanel=nil;panel.delegate=nil;
 if(panel.presentingViewController && !panel.isBeingDismissed)
   [panel dismissViewControllerAnimated:NO completion:nil];
}
- (void)safariViewControllerDidFinish:(UIViewController *)controller{
 if(controller!=_safariPanel)return;
 // SafariServices dismisses after Done. Do not dismiss twice or cancel a newer request.
 _safariPanel.delegate=nil;_safariPanel=nil;[self cancelSignIn];
}
- (BOOL)presentSafariURL:(NSURL *)url from:(UIViewController *)host{
 Class cls=MASystemSafariClass();
 if(!cls || !host || ![host isViewLoaded] || !host.view.window || host.presentedViewController ||
    host.isBeingDismissed || ![[url scheme] isEqualToString:@"https"] ||
    ![[url host] isEqualToString:@"auth.openai.com"] ||
    ![[url path] isEqualToString:@"/api/accounts/authorize"])return NO;
 MASystemSafariAPI *panel=[(MASystemSafariAPI *)[cls alloc] initWithURL:url];
 if(!panel)return NO;
 panel.modalPresentationStyle=UIModalPresentationFullScreen;
 panel.delegate=self;_safariPanel=panel;
 // No animation: the timeout, Done and callback paths can dismiss immediately.
 [host presentViewController:panel animated:NO completion:nil];
 if(!panel.presentingViewController){[self closeSafariPanel];return NO;}
 return YES;
}
- (void)end:(NSError *)error{[self closeSafariPanel];[self closeListener];if(_bg!=UIBackgroundTaskInvalid){[[UIApplication sharedApplication] endBackgroundTask:_bg];_bg=UIBackgroundTaskInvalid;}MAVoidResult b=_finish;_finish=nil;++_attempt;if(b)b(error);}
- (void)cancelSignIn{[self end:MASIWCError(@"Sign-in cancelled.")];}
- (void)testYozoraManually:(BOOL)manual completion:(MAVoidResult)done{
 [self cancelSignIn];_finish=[done copy];
 NSUInteger seq=_attempt;NSString *state=randomText();uint16_t port=0;
 _listener=state?MAListenLocal(&port):-1;int reader=_listener<0?-1:dup(_listener);
 if(reader<0){[self end:MASIWCError(@"Could not start the local navigation test.")];return;}
 NSString *local=[NSString stringWithFormat:@"http://127.0.0.1:%u/mintai/yozora-test?state=%@",port,state];
 _bg=[[UIApplication sharedApplication]beginBackgroundTaskWithExpirationHandler:^{
   if(seq==self->_attempt)[self end:MASIWCError(@"iOS suspended the local test. Return to MintAI and retry.")];
 }];
 dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT,0),^{@autoreleasepool{
   BOOL got=MAWaitForYozoraProbe(reader,port,90,state.UTF8String);close(reader);
   dispatch_async(dispatch_get_main_queue(),^{if(seq!=self->_attempt)return;
     [self end:got?nil:MASIWCError(@"No local callback. Start a fresh test and open it immediately.")];
   });
 }});
 if(manual){[UIPasteboard generalPasteboard].string=local;return;}
 // Only this locally generated synthetic URL is transferred. No arbitrary target is accepted.
 NSURL *outer=[NSURL URLWithString:[@"yozora-mintai://open?" stringByAppendingString:MAFormEncode(@{@"url":local})]];
 if(!outer||![[UIApplication sharedApplication]openURL:outer])[self end:MASIWCError(@"Patched Yozora was not found. Use the manual test with stock Yozora.")];
}
- (void)signIn:(NSString *)client completion:(MAVoidResult)done{
 [self signIn:client inSystemSafariFrom:nil completion:done];
}
- (void)signIn:(NSString *)client inSystemSafariFrom:(UIViewController *)presenter completion:(MAVoidResult)done{
 [self cancelSignIn];_finish=[done copy];NSUInteger seq=_attempt;NSDictionary *db=[self db:YES];NSString *host=S(db[@"host"]),*state=randomText(),*nonce=randomText(),*verifier=randomText();NSDictionary *previous=client?db[@"accounts"][client]:nil;
 if(!host.length||!state||!nonce||!verifier||(client&&(!issued(client)||!previous))){[self end:MASIWCError(@"Unlock the device and check the app’s Keychain entitlements.")];return;}
 uint16_t port=0;_listener=MAListenLocal(&port);int reader=_listener<0?-1:dup(_listener);if(reader<0){[self end:MASIWCError(@"Cannot open a local callback listener.")];return;}
 NSString *redirect=[NSString stringWithFormat:@"http://127.0.0.1:%u/auth/callback",port];
 NSMutableDictionary *q=[@{@"client_id":client?:@"dynamic_agent_client",@"ext_agent_host_id":host,@"response_type":@"code",@"redirect_uri":redirect,@"scope":@"openid profile email offline_access resource.invoke chatgpt.tokens.use.direct",@"resource":resource,@"state":state,@"nonce":nonce,@"code_challenge_method":@"S256",@"code_challenge":challenge(verifier)} mutableCopy];
 // Reauthorization uses the account selector. No stored identity token or email enters the browser URL.
 if(!client)q[@"agent_name_hint"]=@"MintAI OAuth";
 _bg=[[UIApplication sharedApplication]beginBackgroundTaskWithExpirationHandler:^{if(seq==self->_attempt)[self end:MASIWCError(@"iOS suspended the sign-in. Return to the app and try again.")];}];
 NSMutableDictionary *pending=[@{@"state":state} mutableCopy];
 dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT,0),^{@autoreleasepool {
  BOOL got=MAWaitForCallback(reader,port,150,received,(__bridge void *)pending);close(reader);
  dispatch_async(dispatch_get_main_queue(),^{if(seq!=self->_attempt)return;[self closeListener];[self closeSafariPanel];NSDictionary *r=pending[@"result"];NSString *cid=S(r[@"client_id"]);if(client&&!cid.length)cid=client;
   if(!got||S(r[@"error"]).length||!issued(cid)||(client&&![cid isEqual:client])){[self end:MASIWCError(got?@"Consent was declined or the callback was invalid.":@"Timed out waiting for the system browser.")];return;}
   fetch(tokenURL,@{@"grant_type":@"authorization_code",@"code":r[@"code"],@"client_id":cid,@"code_verifier":verifier,@"redirect_uri":redirect,@"resource":resource},^(NSDictionary *tokens,NSError *err){
    if(seq!=self->_attempt)return;if(err||!bearer(tokens)||!S(tokens[@"refresh_token"]).length||!S(tokens[@"id_token"]).length){[self end:err?:MASIWCError(@"Incomplete OAuth token response.")];return;}
    configured(@"jwks_uri",[issuer stringByAppendingString:@"/.well-known/jwks.json"],^(NSString *uri,NSError *metadataError){if(seq!=self->_attempt)return;if(metadataError){[self end:metadataError];return;}
    fetch(uri,nil,^(NSDictionary *keys,NSError *err2){if(seq!=self->_attempt)return;
     NSDictionary *claims=err2?nil:MACheckIDToken(tokens[@"id_token"],keys,cid,nonce);NSDictionary *old=[self db:NO][@"accounts"][cid];
     if(!claims||(old&&![old[@"sub"] isEqual:claims[@"sub"]])){[self end:err2?:MASIWCError(@"The account identity could not be verified.")];return;}
     NSDictionary *p=@{@"sub":claims[@"sub"],@"email":S(claims[@"email"]),@"id_token":tokens[@"id_token"],@"access_token":tokens[@"access_token"],@"refresh_token":tokens[@"refresh_token"],@"scope":S(tokens[@"scope"]),@"expires":@([[NSDate date] timeIntervalSince1970]+[tokens[@"expires_in"] doubleValue])};
     BOOL saved=[self save:p client:cid select:YES];if(saved)[[NSNotificationCenter defaultCenter]postNotificationName:@"MASIWCAccountChanged" object:nil];[self end:!saved?MASIWCError(@"Keychain did not save this account."):!plan(p[@"scope"])?MASIWCError(@"Signed in, but ChatGPT plan usage was not granted."):nil];
    });});
   });
  });
 }});
 NSURL *url=[NSURL URLWithString:[NSString stringWithFormat:@"%@/api/accounts/authorize?%@",issuer,MAFormEncode(q)]];
 if(presenter){
   if(!url||![self presentSafariURL:url from:presenter])[self end:MASIWCError(@"System Safari panel unavailable. Disable the panel option to use the regular system browser.")];
   return;
 }
 if(!url||![[UIApplication sharedApplication] openURL:url])[self end:MASIWCError(@"The system browser could not open.")];
}
- (void)withToken:(MATokenResult)done{
 NSDictionary *db=[self db:NO];NSString *cid=S(db[@"active"]);NSDictionary *p=db[@"accounts"][cid];
 if(!plan(p[@"scope"])||!S(p[@"refresh_token"]).length){done(nil,MASIWCError(@"Sign in with ChatGPT and allow plan usage first."));return;}
 if([p[@"expires"] doubleValue]>[[NSDate date] timeIntervalSince1970]+90&&S(p[@"access_token"]).length){done(p[@"access_token"],nil);return;}
 if(_waiters){if([cid isEqual:_refreshClient])[_waiters addObject:[done copy]];else done(nil,MASIWCError(@"Account changed. Try again."));return;}
 _waiters=[NSMutableArray arrayWithObject:[done copy]];_refreshClient=[cid copy];NSString *old=p[@"refresh_token"];
 fetch(tokenURL,@{@"grant_type":@"refresh_token",@"client_id":cid,@"refresh_token":old,@"resource":resource},^(NSDictionary *j,NSError *e){
  NSDictionary *current=[self db:NO],*before=current[@"accounts"][cid];NSString *tok=nil;
  if(![before[@"refresh_token"] isEqual:old])e=MASIWCError(@"Session changed; the previous token was discarded.");
  NSString *replacement=S(j[@"refresh_token"]);NSData *replacementBytes=[replacement dataUsingEncoding:NSUTF8StringEncoding],*oldBytes=[old dataUsingEncoding:NSUTF8StringEncoding];
  if(!e&&bearer(j)&&!MAOAuthReplacementValid(replacementBytes.bytes,replacementBytes.length,oldBytes.bytes,oldBytes.length))
   e=MASIWCError(@"OpenAI did not return a valid replacement refresh token. Sign in again.");
  if(!e&&bearer(j)){NSMutableDictionary *fresh=[before mutableCopy];fresh[@"access_token"]=j[@"access_token"];fresh[@"expires"]=@([[NSDate date]timeIntervalSince1970]+[j[@"expires_in"]doubleValue]);fresh[@"refresh_token"]=replacement;if(j[@"scope"])fresh[@"scope"]=S(j[@"scope"]);
   if(![self save:fresh client:cid select:NO])e=MASIWCError(@"Keychain could not save the refreshed token.");else if(![current[@"active"] isEqual:cid]||!plan(fresh[@"scope"]))e=MASIWCError(@"Account or plan permission changed.");else tok=fresh[@"access_token"];
  }else if(!e)e=MASIWCError(@"Invalid refreshed token. Sign in again.");NSArray *w=[self->_waiters copy];self->_waiters=nil;self->_refreshClient=nil;for(MATokenResult callback in w)callback(tok,e);
 });
}
- (void)signOut:(MAVoidResult)done{[self cancelSignIn];NSDictionary *db=[self db:NO];NSString *cid=S(db[@"active"]);NSDictionary *p=db[@"accounts"][cid];if(!p){done(nil);return;}NSDictionary *clean=@{@"sub":S(p[@"sub"]),@"email":S(p[@"email"])};
 if(![self save:clean client:cid select:NO]){done(MASIWCError(@"Could not clear Keychain. Revoke the app in ChatGPT Settings."));return;}[[NSNotificationCenter defaultCenter]postNotificationName:@"MASIWCAccountChanged" object:nil];if(!S(p[@"refresh_token"]).length){done(nil);return;}
 NSError *notRevoked=MASIWCError(@"Signed out locally. Remote revocation was not confirmed; disconnect the app in ChatGPT Settings.");
 configured(@"revocation_endpoint",[issuer stringByAppendingString:@"/api/accounts/oauth/revoke"],^(NSString *uri,NSError *err){if(err){done(notRevoked);return;}
  fetch(uri,@{@"client_id":cid,@"token_type_hint":@"refresh_token",@"token":p[@"refresh_token"]},^(NSDictionary *r,NSError *e){done(e?notRevoked:nil);});
 });
}
@end
