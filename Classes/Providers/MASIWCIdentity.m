// MintAI OAuth fork • GPL-3.0. Standard Apple Security APIs verify RS256.
#import <Security/Security.h>
#import <CommonCrypto/CommonDigest.h>
#import "MASIWCInternal.h"
#include <string.h>

static const char alpha[]="ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_";
NSString *MAURL64(NSData *data) {
 const unsigned char *b=data.bytes; NSMutableString *s=[NSMutableString string];
 for(NSUInteger i=0;i<data.length;i+=3) {
  NSUInteger rem=data.length-i; unsigned w=(b[i]<<16)|(rem>1?b[i+1]<<8:0)|(rem>2?b[i+2]:0);
  [s appendFormat:@"%c%c",alpha[(w>>18)&63],alpha[(w>>12)&63]];
  if(rem>1)[s appendFormat:@"%c",alpha[(w>>6)&63]]; if(rem>2)[s appendFormat:@"%c",alpha[w&63]];
 }
 return s;
}
static NSData *decode64(NSString *s) {
 if(![s isKindOfClass:[NSString class]]||!s.length||s.length%4==1||s.length>65536)return nil;
 NSMutableData *d=[NSMutableData data];unsigned acc=0,bits=0;
 for(NSUInteger i=0;i<s.length;i++){unichar c=[s characterAtIndex:i];const char *p=(c>0&&c<128)?strchr(alpha,c):NULL;
 if(!p)return nil;acc=(acc<<6)|(unsigned)(p-alpha);bits+=6;if(bits>=8){bits-=8;unsigned char byte=acc>>bits;[d appendBytes:&byte length:1];}}
 return [MAURL64(d) isEqual:s]?d:nil;
}
static NSString *esc(NSString *s) {
 NSData *d=[s dataUsingEncoding:NSUTF8StringEncoding];const unsigned char *b=d.bytes;NSMutableString *out=[NSMutableString string];
 for(NSUInteger i=0;i<d.length;i++){unsigned c=b[i];if((c>='a'&&c<='z')||(c>='A'&&c<='Z')||(c>='0'&&c<='9')||(c&&strchr("-._~",c))) [out appendFormat:@"%c",c];else [out appendFormat:@"%%%02X",c];}return out;
}
NSString *MAFormEncode(NSDictionary *fields){NSMutableArray *a=[NSMutableArray array];for(NSString *k in fields)[a addObject:[NSString stringWithFormat:@"%@=%@",esc(k),esc(fields[k])]];return [a componentsJoinedByString:@"&"];}
NSDictionary *MAQueryPairs(NSString *query){
 NSMutableDictionary *out=[NSMutableDictionary dictionary];for(NSString *pair in [query componentsSeparatedByString:@"&"]){
 NSRange eq=[pair rangeOfString:@"="];if(eq.location==NSNotFound||!eq.location)return nil;
 NSString *(^unesc)(NSString*)=^NSString*(NSString *s){return [[s stringByReplacingOccurrencesOfString:@"+" withString:@" "] stringByReplacingPercentEscapesUsingEncoding:NSUTF8StringEncoding];};
 NSString *k=unesc([pair substringToIndex:eq.location]),*v=unesc([pair substringFromIndex:NSMaxRange(eq)]);
 if(!k||!v||out[k])return nil;out[k]=v;}return out;
}
static NSData *tlv(uint8_t tag,NSData *body) {
 NSMutableData *out=[NSMutableData dataWithBytes:&tag length:1];uint8_t len[4];NSUInteger n=body.length;
 if(n<128){len[0]=(uint8_t)n;[out appendBytes:len length:1];}else if(n<=65535){int count=n<=255?1:2;len[0]=128|count;len[1]=(uint8_t)(n>>(8*(count-1)));if(count==2)len[2]=n&255;[out appendBytes:len length:count+1];}else{return nil;}
 [out appendData:body];return out;
}
static NSData *integer(NSData *n) {const uint8_t *p=n.bytes;if(!n.length||!p[0])return nil;NSMutableData *v=[NSMutableData dataWithLength:(p[0]&0x80)?1:0];[v appendData:n];return tlv(0x02,v);}
static NSDictionary *dictJSON(NSData *d){id o=d?[NSJSONSerialization JSONObjectWithData:d options:0 error:NULL]:nil;return [o isKindOfClass:[NSDictionary class]]?o:nil;}
NSDictionary *MACheckIDToken(NSString *jwt,NSDictionary *keys,NSString *client,NSString *nonce) {
 if(![jwt isKindOfClass:[NSString class]]||jwt.length>65536)return nil;
 NSArray *parts=[jwt componentsSeparatedByString:@"."];if(parts.count!=3)return nil;
 NSDictionary *head=dictJSON(decode64(parts[0]));if(![head[@"alg"] isEqual:@"RS256"]||![head[@"kid"] isKindOfClass:[NSString class]]||head[@"crit"])return nil;
 NSDictionary *key=nil;if(![keys[@"keys"] isKindOfClass:[NSArray class]])return nil;
 for(id row in keys[@"keys"]){if(![row isKindOfClass:[NSDictionary class]]||![row[@"kid"] isEqual:head[@"kid"]])continue;if(key)return nil;key=row;}
 if(![key[@"kty"] isEqual:@"RSA"]||(key[@"use"]&&![key[@"use"] isEqual:@"sig"])||(key[@"alg"]&&![key[@"alg"] isEqual:@"RS256"]))return nil;
 NSData *n=decode64(key[@"n"]),*e=decode64(key[@"e"]),*sig=decode64(parts[2]);if(n.length<256||n.length>1024||!e.length||e.length>8||sig.length!=n.length)return nil;
 NSData *mod=integer(n),*exp=integer(e);if(!mod||!exp)return nil;NSMutableData *seq=[mod mutableCopy];[seq appendData:exp];
 // SecKeyCreateWithData is unavailable on iOS 6. Import only OpenAI's public key,
 // under a fresh temporary tag in our access group, then delete it immediately.
 CFUUIDRef u=CFUUIDCreate(NULL);NSString *tag=CFBridgingRelease(CFUUIDCreateString(NULL,u));CFRelease(u);
 NSDictionary *q=@{(__bridge id)kSecClass:(__bridge id)kSecClassKey,(__bridge id)kSecAttrKeyType:(__bridge id)kSecAttrKeyTypeRSA,(__bridge id)kSecAttrKeyClass:(__bridge id)kSecAttrKeyClassPublic,(__bridge id)kSecAttrApplicationTag:[tag dataUsingEncoding:NSUTF8StringEncoding]};
 NSMutableDictionary *import=[q mutableCopy];import[(__bridge id)kSecValueData]=tlv(0x30,seq);import[(__bridge id)kSecReturnRef]=@YES;
 CFTypeRef ref=NULL;OSStatus st=SecItemAdd((__bridge CFDictionaryRef)import,&ref);if(st!=errSecSuccess)return nil;if(!ref){SecItemDelete((__bridge CFDictionaryRef)q);return nil;}
 NSData *signedBytes=[[NSString stringWithFormat:@"%@.%@",parts[0],parts[1]] dataUsingEncoding:NSASCIIStringEncoding];unsigned char digest[CC_SHA256_DIGEST_LENGTH];CC_SHA256(signedBytes.bytes,(CC_LONG)signedBytes.length,digest);
 st=SecKeyRawVerify((SecKeyRef)ref,kSecPaddingPKCS1SHA256,digest,sizeof(digest),sig.bytes,sig.length);CFRelease(ref);SecItemDelete((__bridge CFDictionaryRef)q);if(st!=errSecSuccess)return nil;
 NSDictionary *c=dictJSON(decode64(parts[1]));id aud=c[@"aud"];BOOL audience=[aud isEqual:client]||([aud isKindOfClass:[NSArray class]]&&[aud containsObject:client]&&([aud count]==1||[c[@"azp"] isEqual:client]));
 if(!audience||(c[@"azp"]&&![c[@"azp"] isEqual:client])||![c[@"iss"] isEqual:@"https://auth.openai.com"]||![c[@"nonce"] isEqual:nonce]||![c[@"sub"] isKindOfClass:[NSString class]]||![c[@"sub"] length]||![c[@"exp"] isKindOfClass:[NSNumber class]]||[c[@"exp"] doubleValue]<=[[NSDate date] timeIntervalSince1970])return nil;return c;
}
static NSDictionary *storeKey(void){return @{(__bridge id)kSecClass:(__bridge id)kSecClassGenericPassword,(__bridge id)kSecAttrService:@"org.retrotalk.mintai.oauth",(__bridge id)kSecAttrAccount:@"accounts-v1"};}
NSDictionary *MAReadOAuthStore(OSStatus *status){NSMutableDictionary *q=[storeKey() mutableCopy];q[(__bridge id)kSecReturnData]=@YES;CFTypeRef v=NULL;*status=SecItemCopyMatching((__bridge CFDictionaryRef)q,&v);return *status==errSecSuccess?dictJSON(CFBridgingRelease(v)):nil;}
BOOL MAWriteOAuthStore(NSDictionary *db){NSData *data=[NSJSONSerialization dataWithJSONObject:db options:0 error:NULL];if(!data)return NO;
 NSDictionary *q=storeKey();NSDictionary *v=@{(__bridge id)kSecValueData:data};OSStatus s=SecItemUpdate((__bridge CFDictionaryRef)q,(__bridge CFDictionaryRef)v);
 if(s==errSecItemNotFound){NSMutableDictionary *n=[q mutableCopy];[n addEntriesFromDictionary:v];n[(__bridge id)kSecAttrAccessible]=(__bridge id)kSecAttrAccessibleWhenUnlockedThisDeviceOnly;s=SecItemAdd((__bridge CFDictionaryRef)n,NULL);}return s==errSecSuccess;}
