// MintAI OAuth fork • GPL-3.0
#import "MASIWCSettings.h"
#import "MASIWCProvider.h"
#import "MASIWC.h"
#import "MAProviderRegistry.h"
#import "MALocalization.h"
#import "MATheme.h"
@interface MASIWCSettings ()
@property(nonatomic,strong) MASIWCProvider *planProvider;
@property(nonatomic,strong) NSArray *saved,*models;
@property(nonatomic,copy) NSString *status,*yozoraStatus;
@property(nonatomic,assign) BOOL busy,authenticating,yozoraBusy;
@end
@implementation MASIWCSettings
- (BOOL)useSystemPanel{return [MASIWC hasSystemSafariPanel]&&[[NSUserDefaults standardUserDefaults]boolForKey:@"MAOAuthUseSafariPanel"]; }

- (instancetype)initWithPlan:(MASIWCProvider*)p{if((self=[super initWithStyle:UITableViewStyleGrouped])){_planProvider=p;self.title=p.displayName;}return self;}
- (void)refresh{self.saved=[[MASIWC shared]accounts];[self.tableView reloadData];}
- (void)viewWillAppear:(BOOL)animated{[super viewWillAppear:animated];[self refresh];}
- (NSInteger)numberOfSectionsInTableView:(UITableView*)t{return 4;}
- (NSInteger)tableView:(UITableView*)t numberOfRowsInSection:(NSInteger)s{return s==0?(NSInteger)self.saved.count+1+([MASIWC hasSystemSafariPanel]?1:0):s==1?(NSInteger)self.models.count+1:2;}
- (NSString*)tableView:(UITableView*)t titleForHeaderInSection:(NSInteger)s{return s==0?MALocalizedString(@"Аккаунты"):s==1?MALocalizedString(@"Модель"):s==3?@"Yozora":@"ChatGPT";}
- (NSString*)tableView:(UITableView*)t titleForFooterInSection:(NSInteger)s{if(s==3)return self.yozoraStatus?:MALocalizedString(@"Обычная Yozora: скопируйте тест и вставьте в адресную строку. Автотест требует специальной сборки Yozora. Обе проверки локальные, без аккаунта. Для входа используется только системный браузер.");if(s!=0)return nil;return self.status?:MALocalizedString(@"Вход открывается в системном браузере. Переписки ChatGPT не импортируются.");}
- (UITableViewCell*)tableView:(UITableView*)t cellForRowAtIndexPath:(NSIndexPath*)i{
 UITableViewCell *c=[t dequeueReusableCellWithIdentifier:MAThemedReuseID(@"OAuth")];if(!c)c=[[UITableViewCell alloc]initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:MAThemedReuseID(@"OAuth")];c.detailTextLabel.text=nil;c.accessoryType=UITableViewCellAccessoryNone;
 if(i.section==3){
   if(i.row==0)c.textLabel.text=MALocalizedString(@"Скопировать тест для Yozora");
   else c.textLabel.text=MALocalizedString(@"Автотест Yozora");
   c.detailTextLabel.text=MALocalizedString(i.row==0?@"Обычная Yozora · без аккаунта":@"Специальная сборка · без аккаунта");
   if(self.yozoraBusy){c.detailTextLabel.text=MALocalizedString(@"Нажмите для отмены");}
 }
 else if(i.section==0&&i.row<(NSInteger)self.saved.count){NSDictionary *p=self.saved[i.row];c.textLabel.text=[p[@"email"] length]?p[@"email"]:@"ChatGPT";c.detailTextLabel.text=p[@"client_id"];if([[MASIWC shared].selected isEqual:p[@"client_id"]])c.accessoryType=UITableViewCellAccessoryCheckmark;}
 else if(i.section==0&&i.row==(NSInteger)self.saved.count+1){
   c.textLabel.text=MALocalizedString(@"Окно Safari в MintAI");
   c.detailTextLabel.text=MALocalizedString([self useSystemPanel]?@"Включено · системный движок Safari":@"Выключено · открывается отдельный браузер");
   if([self useSystemPanel])c.accessoryType=UITableViewCellAccessoryCheckmark;
 }
 else if(i.section==0)c.textLabel.text=self.authenticating?MALocalizedString(@"Отменить вход"):@"Continue with ChatGPT";
 else if(i.section==1&&i.row==0)c.textLabel.text=MALocalizedString(@"Загрузить доступные модели");
 else if(i.section==1){NSDictionary *m=self.models[i.row-1];c.textLabel.text=m[@"name"];c.detailTextLabel.text=m[@"slug"];if([m[@"slug"] isEqual:self.planProvider.model])c.accessoryType=UITableViewCellAccessoryCheckmark;}
 else if(i.row==0){c.textLabel.text=MALocalizedString(@"Сделать активным");if([MAProviderRegistry sharedRegistry].activeProvider==self.planProvider)c.accessoryType=UITableViewCellAccessoryCheckmark;}
 else c.textLabel.text=MALocalizedString(@"Выйти из ChatGPT");return c;
}
- (void)tableView:(UITableView*)t didSelectRowAtIndexPath:(NSIndexPath*)i{
 [t deselectRowAtIndexPath:i animated:YES];if(self.busy){if((self.yozoraBusy&&i.section==3)||(self.authenticating&&i.section==0&&i.row==(NSInteger)self.saved.count))[[MASIWC shared]cancelSignIn];return;}
 if(i.section==3){
   BOOL manual=i.row==0;self.busy=self.authenticating=self.yozoraBusy=YES;
   self.yozoraStatus=MALocalizedString(manual?@"Ссылка скопирована. Откройте Yozora, вставьте в адресную строку и вернитесь в MintAI.":@"Ожидание локального запроса Yozora…");[self refresh];
   [[MASIWC shared]testYozoraManually:manual completion:^(NSError *e){
     self.busy=self.authenticating=self.yozoraBusy=NO;self.yozoraStatus=e.localizedDescription?:MALocalizedString(manual?@"PASS: адрес открыт. Это не вход в аккаунт.":@"PASS: автотест завершён. Вход в аккаунт не проверялся.");[self refresh];
   }];return;
 }
 if(i.section==0&&i.row==(NSInteger)self.saved.count+1){
   [[NSUserDefaults standardUserDefaults]setBool:![self useSystemPanel] forKey:@"MAOAuthUseSafariPanel"];
   self.status=MALocalizedString([self useSystemPanel]?@"Нажмите Continue with ChatGPT для входа в системном окне Safari.":@"Вход откроется в отдельном системном браузере.");
   [self refresh];return;
 }
 if(i.section==0){self.busy=YES;self.authenticating=YES;self.status=MALocalizedString(@"Ожидание системного браузера…");[self refresh];NSString *client=i.row<(NSInteger)self.saved.count?self.saved[i.row][@"client_id"]:nil;
 [[MASIWC shared]signIn:client inSystemSafariFrom:([self useSystemPanel]?self:nil) completion:^(NSError *e){self.busy=NO;self.authenticating=NO;self.models=nil;self.status=e.localizedDescription?:MALocalizedString(@"Вход выполнен. Загрузите модели.");[self refresh];}];}
 else if(i.section==1&&i.row==0){self.busy=YES;self.status=MALocalizedString(@"Загрузка…");[self refresh];[self.planProvider listModels:^(NSArray *models,NSError *err){self.busy=NO;self.models=models;self.status=err.localizedDescription;[self refresh];}];}
 else if(i.section==1){self.planProvider.model=self.models[i.row-1][@"slug"];[self refresh];}
 else if(i.row==0){if([[MASIWC shared]canUsePlan]&&self.planProvider.model.length){[MAProviderRegistry sharedRegistry].activeProvider=self.planProvider;[self.navigationController popViewControllerAnimated:YES];}else{self.status=MALocalizedString(@"Сначала войдите и выберите модель.");[self refresh];}}
 else{self.busy=YES;self.models=nil;[[MASIWC shared]signOut:^(NSError *e){self.busy=NO;self.status=e.localizedDescription?:MALocalizedString(@"Вы вышли.");[self refresh];}];}
}
@end
