#!/usr/bin/env python3
"""Static wiring checks supplement (do not replace) iOS/real provider acceptance tests."""
import pathlib,plistlib,unittest
P=pathlib.Path(__file__).resolve().parents[1]
def text(p):return (P/p).read_text()
class Wiring(unittest.TestCase):
    def test_new_provider_is_reachable_independently_of_api_key_fields(self):
        reg=text('Classes/Providers/MAProviderRegistry.m')
        self.assertIn('[[MAOpenAIProvider alloc] init]',reg);self.assertIn('[[MASIWCProvider alloc] init]',reg)
        settings=text('Classes/Settings/MAProvidersSettingsViewController.m')
        self.assertLess(settings.index('initWithPlan:'),settings.index('if (self.quickSelection'))
        page=text('Classes/Settings/MASIWCSettings.m')
        for needle in ['signIn:client','listModels:', 'Continue with ChatGPT','activeProvider=self.planProvider','signOut:']:self.assertIn(needle,page)
    def test_yozora_settings_can_only_start_a_neutral_test(self):
        page=text('Classes/Settings/MASIWCSettings.m');self.assertIn('testYozoraManually:manual',page)
        auth=text('Classes/Providers/MASIWC.m')
        probe=auth.split('- (void)testYozoraManually:',1)[1].split('- (void)signIn:',1)[0]
        for needle in ['MAListenLocal','MAWaitForYozoraProbe','http://127.0.0.1:%u/mintai/yozora-test?state=%@','if(manual){[UIPasteboard generalPasteboard].string=local;return;}', 'yozora-mintai://open?', 'MAFormEncode(@{@"url":local})', 'openURL:outer']:
            self.assertIn(needle,probe)
        for forbidden in ['https://','fetch(', 'issuer','code_verifier','NSHTTPCookie','id_token','MAReadOAuthStore','db:YES','access_token','login_hint']:
            self.assertNotIn(forbidden,probe)
        real=auth.split('- (void)signIn:',1)[1]
        self.assertNotIn('yozora-mintai',real);self.assertNotIn('UIPasteboard',real)
    def test_reauthorization_keeps_identity_out_of_browser_url(self):
        auth=text('Classes/Providers/MASIWC.m')
        real=auth.split('- (void)signIn:',1)[1].split('- (void)withToken:',1)[0]
        for hint in ['id_token_hint','login_hint']:
            self.assertNotIn(hint,real)
        self.assertIn('client?:@"dynamic_agent_client"',real)
        self.assertIn('MACheckIDToken',real)
    def test_refresh_guard_precedes_atomic_store(self):
        auth=text('Classes/Providers/MASIWC.m')
        refresh=auth.split('- (void)withToken:',1)[1].split('- (void)signOut:',1)[0]
        self.assertIn('if(!e&&bearer(j)&&!MAOAuthReplacementValid(',refresh)
        self.assertLess(refresh.index('MAOAuthReplacementValid('),refresh.index('if(!e&&bearer(j)){'))
        self.assertIn('fresh[@"refresh_token"]=replacement;',refresh)
        self.assertNotIn('if(S(j[@"refresh_token"]).length)',refresh)
        self.assertIn('valid replacement refresh token. Sign in again.',refresh)
    def test_isolated_installer(self):
        with (P/'Resources/Info.plist').open('rb') as f:i=plistlib.load(f)
        with (P/'entitlements.plist').open('rb') as f:e=plistlib.load(f)
        b=i['CFBundleIdentifier'];self.assertNotEqual(b,'com.lime.mintai')
        self.assertEqual(e['application-identifier'],b);self.assertEqual(e['keychain-access-groups'],[b]);self.assertIn('Package: '+b+'\n',text('control'));self.assertIn('APPLICATION_NAME = '+i['CFBundleExecutable']+'\n',text('Makefile'))
    def test_oauth_and_inference_are_not_generic_bearer_api_keys(self):
        a=text('Classes/Providers/MASIWC.m');p=text('Classes/Providers/MASIWCProvider.m');oid=text('Classes/Providers/MASIWCIdentity.m')
        for s in ['dynamic_agent_client','code_challenge_method','S256','127.0.0.1:%u/auth/callback','openURL:url','MACheckIDToken', 'chatgpt.tokens.use.direct']:self.assertIn(s,a)
        self.assertIn('SecKeyRawVerify',oid);self.assertIn('kSecAttrAccessibleWhenUnlockedThisDeviceOnly',oid)
        self.assertNotIn('backend-api',p+a);self.assertNotIn('chat/completions',p);self.assertNotIn('UIWebView',a);self.assertNotIn('WKWebView',a)
        for s in ['https://api.openai.com/v1/responses','@"stream":@YES','@"store":@NO','response.completed','response.incomplete','response.failed','https://api.openai.com/v1/models']:self.assertIn(s,p)
if __name__=='__main__':unittest.main()
