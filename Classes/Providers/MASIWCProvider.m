// MintAI OAuth fork • GPL-3.0. Separate transport: OAuth tokens never enter the configurable provider registry.
#import "MASIWCProvider.h"
#import "MASIWC.h"
#import "MAHTTPClient.h"
#import "MAEventStream.h"
#import "MAMessage.h"
static NSString *const modelURL=@"https://api.openai.com/v1/models",*const responsesURL=@"https://api.openai.com/v1/responses";
@interface MASIWCJob:NSObject<MACancellableRequest>{
 @public MAEventStream reader;
}
@property(nonatomic,strong)id<MACancellableRequest> task;
@property(nonatomic,assign)BOOL cancelled,complete;
@property(nonatomic,strong)NSError *failure;
@property(nonatomic,copy)MAProviderCompletion interrupted;
@property(nonatomic,strong)NSMutableString *answer;
@end
@implementation MASIWCJob
- (instancetype)init{if((self=[super init])){_answer=[NSMutableString string];[[NSNotificationCenter defaultCenter]addObserver:self selector:@selector(accountChanged:) name:@"MASIWCAccountChanged" object:nil];}return self;}
- (void)accountChanged:(NSNotification*)n{MAProviderCompletion f=self.interrupted;[self cancel];if(f)f(nil,MASIWCError(@"ChatGPT account changed. Request cancelled."));}
- (void)cancel{self.cancelled=YES;self.interrupted=nil;[self.task cancel];self.task=nil;}
- (void)dealloc{[[NSNotificationCenter defaultCenter]removeObserver:self];MAEventFree(&reader);}
@end
static int onEvent(const char *bytes,size_t length,void *ctx){
 MASIWCJob *job=(__bridge MASIWCJob *)ctx;
 NSData *d=[NSData dataWithBytesNoCopy:(void*)bytes length:length freeWhenDone:NO];
 id value=[NSJSONSerialization JSONObjectWithData:d options:0 error:NULL];
 if(![value isKindOfClass:[NSDictionary class]]){job.failure=MASIWCError(@"Malformed Responses stream.");return 1;}
 NSString *type=value[@"type"];
 if([type isEqual:@"response.completed"]){job.complete=YES;return 1;}
 if([type isEqual:@"response.failed"]||[type isEqual:@"response.incomplete"]||[type isEqual:@"error"]){job.failure=MASIWCError(@"OpenAI did not complete this response.");return 1;}
 if([type isEqual:@"response.output_text.delta"]||[type isEqual:@"response.refusal.delta"]){id text=value[@"delta"];if(![text isKindOfClass:[NSString class]]||job.answer.length+[text length]>2*1024*1024){job.failure=MASIWCError(@"Invalid or oversized response.");return 1;}[job.answer appendString:text];}return 0;
}
@implementation MASIWCProvider
- (NSString*)identifier{return @"chatgpt-plan";}
- (NSString*)displayName{return @"ChatGPT (OAuth)";}
- (BOOL)requiresAPIKey{return NO;}
- (NSString*)apiKey{return nil;} - (void)setApiKey:(NSString*)ignored{}
- (NSString*)baseURLString{return @"https://api.openai.com/v1";} - (void)setBaseURLString:(NSString*)ignored{}
- (NSString*)modelPref{NSString *cid=[MASIWC shared].selected;return cid.length?[@"MAOAuthModel." stringByAppendingString:cid]:nil;}
- (NSString*)model{NSString *k=self.modelPref;return k?[[NSUserDefaults standardUserDefaults]stringForKey:k]:nil;}
- (void)setModel:(NSString*)v{NSString *k=self.modelPref;if(k&&v.length)[[NSUserDefaults standardUserDefaults]setObject:v forKey:k];}
- (void)listModels:(void(^)(NSArray *,NSError *))done{
 NSString *cid=[MASIWC shared].selected;[[MASIWC shared]withToken:^(NSString *token,NSError *error){if(error){done(nil,error);return;}NSMutableURLRequest *req=[NSMutableURLRequest requestWithURL:[NSURL URLWithString:modelURL]];
 [req setValue:@"MintAIOAuth/1.2 (legacy iOS)" forHTTPHeaderField:@"User-Agent"];[req setValue:[@"Bearer " stringByAppendingString:token] forHTTPHeaderField:@"Authorization"];
 [MAHTTPClient sendVoiceRequest:req completion:^(NSURLResponse *r,NSData *body,NSError *e){if(e||[(NSHTTPURLResponse*)r statusCode]!=200||![cid isEqual:[MASIWC shared].selected]){done(nil,e?:MASIWCError(@"Could not fetch models for this account."));return;}
 id j=body?[NSJSONSerialization JSONObjectWithData:body options:0 error:NULL]:nil;id entries=[j isKindOfClass:[NSDictionary class]]?j[@"models"]:nil;NSMutableArray *a=[NSMutableArray array];if([entries isKindOfClass:[NSArray class]])for(id m in entries){if([m isKindOfClass:[NSDictionary class]]&&[m[@"visibility"] isEqual:@"list"]&&[m[@"slug"] isKindOfClass:[NSString class]]&&[m[@"slug"] length])[a addObject:@{@"slug":m[@"slug"],@"name":[m[@"display_name"] isKindOfClass:[NSString class]]?m[@"display_name"]:m[@"slug"]}];}done(a,a.count?nil:MASIWCError(@"No eligible models were returned."));}];}];
}
- (void)sendMessages:(NSArray*)m completion:(MAProviderCompletion)c{[self sendMessages:m progress:nil completion:c];}
- (id<MACancellableRequest>)sendCallMessages:(NSArray*)m completion:(MAProviderCompletion)c{return [self sendMessages:m progress:nil completion:c];}
- (id<MACancellableRequest>)sendMessages:(NSArray*)messages progress:(MAProviderProgress)progress completion:(MAProviderCompletion)done{
 MASIWCJob *job=[MASIWCJob new];job.interrupted=done;NSString *model=self.model,*cid=[MASIWC shared].selected;
 [[MASIWC shared]withToken:^(NSString *token,NSError *e){if(job.cancelled)return;if(e||!model.length||![cid isEqual:[MASIWC shared].selected]){job.interrupted=nil;done(nil,e?:MASIWCError(@"Choose a model for this account in Settings → Chat."));return;}
 NSMutableArray *input=[NSMutableArray array];for(MAMessage *m in messages){id content=m.content?:@"";if(m.image){NSString *jpeg=[m imageBase64JPEG];if(!jpeg.length){job.interrupted=nil;done(nil,MASIWCError(@"Cannot encode the attached photo."));return;}content=@[@{@"type":@"input_text",@"text":content},@{@"type":@"input_image",@"image_url":[@"data:image/jpeg;base64," stringByAppendingString:jpeg]}];}[input addObject:@{@"role":[m roleString],@"content":content}];}
 NSMutableURLRequest *r=[NSMutableURLRequest requestWithURL:[NSURL URLWithString:responsesURL] cachePolicy:NSURLRequestReloadIgnoringLocalCacheData timeoutInterval:180];r.HTTPMethod=@"POST";[r setValue:@"MintAIOAuth/1.2 (legacy iOS)" forHTTPHeaderField:@"User-Agent"];[r setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];[r setValue:@"text/event-stream" forHTTPHeaderField:@"Accept"];[r setValue:[@"Bearer " stringByAppendingString:token] forHTTPHeaderField:@"Authorization"];
 r.HTTPBody=[NSJSONSerialization dataWithJSONObject:@{@"model":model,@"input":input,@"stream":@YES,@"store":@NO} options:0 error:NULL];if(!r.HTTPBody){job.interrupted=nil;done(nil,MASIWCError(@"Invalid message."));return;}
 __block BOOL finished=NO;void (^finish)(NSError*)=^(NSError *err){if(finished||job.cancelled)return;finished=YES;job.interrupted=nil;[job.task cancel];job.task=nil;if(err||!job.complete||!job.answer.length)done(nil,err?:MASIWCError(@"The stream ended before a complete answer."));else done([job.answer copy],nil);};
 job.task=[MAHTTPClient sendRequest:r chunk:^(NSData *part){if(finished||job.cancelled)return;NSUInteger before=job.answer.length;
 int state=MAEventFeed(&job->reader,part.bytes,part.length,onEvent,(__bridge void*)job);if(state<0)job.failure=MASIWCError(@"Invalid event stream.");if(progress&&before!=job.answer.length)progress([job.answer copy]);if(state)finish(job.failure);
 } completion:^(NSURLResponse *resp,NSData *body,NSError *err){if(finished||job.cancelled)return;NSInteger st=[(NSHTTPURLResponse*)resp statusCode];if(!err&&st==200){int state=MAEventFeed(&job->reader,NULL,0,onEvent,(__bridge void*)job);if(state<0)job.failure=MASIWCError(@"Invalid event stream.");}finish(err?:job.failure?:(st!=200?MASIWCError([NSString stringWithFormat:@"OpenAI: HTTP %ld",(long)st]):nil));}];
 }];return job;
}
@end
