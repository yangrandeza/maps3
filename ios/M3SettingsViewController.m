// Maps3 — yangrandeza — MIT License

#import "M3SettingsViewController.h"
#import "M3APIClient.h"
#import "M3AboutViewController.h"
#import "M3LanguageViewController.h"
#import "M3Locale.h"
#import "M3SunCalc.h"
#import "M3Theme.h"
#import "M3TileStore.h"

@interface M3SettingsViewController () <UITextFieldDelegate>
@property (strong, nonatomic) UITextField *serverField;
@property (strong, nonatomic) UITextField *passwordField;
@property (strong, nonatomic) UILabel *statusLabel;
@property (strong, nonatomic) UISegmentedControl *themeControl;
@property (strong, nonatomic) UISwitch *voiceSwitch;
@property (strong, nonatomic) UISwitch *headingSwitch;
@property (copy, nonatomic) NSString *cacheStatus;
@end

@implementation M3SettingsViewController

- (instancetype)init {
    self = [super initWithStyle:UITableViewStyleGrouped];
    if (self) self.title = M3Text(@"settings.title");
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    self.serverField = [self field:M3Text(@"settings.serverPlaceholder") secure:NO];
    self.serverField.text = [defaults stringForKey:@"m3.serverURL"];
    self.serverField.keyboardType = UIKeyboardTypeURL;
    self.passwordField = [self field:M3Text(@"settings.passwordPlaceholder") secure:YES];
    self.passwordField.text = [defaults stringForKey:@"m3.password"];
    self.statusLabel = [[UILabel alloc] initWithFrame:CGRectMake(16, 8, 440, 36)];
    self.statusLabel.font = [UIFont systemFontOfSize:15];
    self.statusLabel.numberOfLines = 2;
    self.themeControl = [[UISegmentedControl alloc] initWithItems:@[M3Text(@"theme.auto"), M3Text(@"theme.light"), M3Text(@"theme.dark")]];
    NSString *theme = [defaults stringForKey:@"m3.theme"] ?: @"auto";
    self.themeControl.selectedSegmentIndex = [theme isEqualToString:@"light"] ? 1 : ([theme isEqualToString:@"dark"] ? 2 : 0);
    [self.themeControl addTarget:self action:@selector(save) forControlEvents:UIControlEventValueChanged];
    self.voiceSwitch = [[UISwitch alloc] init];
    self.voiceSwitch.on = [defaults boolForKey:@"m3.voiceEnabled"];
    [self.voiceSwitch addTarget:self action:@selector(save) forControlEvents:UIControlEventValueChanged];
    self.headingSwitch = [[UISwitch alloc] init];
    self.headingSwitch.on = [defaults boolForKey:@"m3.headingUp"];
    [self.headingSwitch addTarget:self action:@selector(save) forControlEvents:UIControlEventValueChanged];
    [self applyTheme];
}

- (void)applyTheme {
    self.view.backgroundColor = [M3Theme baseColor];
    [M3Theme applyTableView:self.tableView];
    [M3Theme applyNavigationBar:self.navigationController.navigationBar];
    [M3Theme applyTextField:self.serverField];
    [M3Theme applyTextField:self.passwordField];
    self.statusLabel.textColor = [M3Theme secondaryTextColor];
    self.themeControl.tintColor = [M3Theme accentColor];
    self.voiceSwitch.onTintColor = [M3Theme accentColor];
    self.headingSwitch.onTintColor = [M3Theme accentColor];
    [self.tableView reloadData];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self applyTheme];
}

- (void)tableView:(UITableView *)tableView willDisplayHeaderView:(UIView *)view forSection:(NSInteger)section {
    [M3Theme applySectionChrome:view];
}

- (void)tableView:(UITableView *)tableView willDisplayFooterView:(UIView *)view forSection:(NSInteger)section {
    [M3Theme applySectionChrome:view];
}

- (UITextField *)field:(NSString *)placeholder secure:(BOOL)secure {
    UITextField *field = [[UITextField alloc] initWithFrame:CGRectMake(0, 0, 280, 32)];
    field.placeholder = placeholder;
    field.autocapitalizationType = UITextAutocapitalizationTypeNone;
    field.autocorrectionType = UITextAutocorrectionTypeNo;
    field.clearButtonMode = UITextFieldViewModeWhileEditing;
    field.secureTextEntry = secure;
    field.delegate = self;
    field.font = [M3Theme bodyFont];
    [M3Theme applyTextField:field];
    return field;
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    [self save];
}

- (void)save {
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    [defaults setObject:self.serverField.text ?: @"" forKey:@"m3.serverURL"];
    [defaults setObject:self.passwordField.text ?: @"" forKey:@"m3.password"];
    NSArray *modes = @[@"auto", @"light", @"dark"];
    NSInteger index = self.themeControl.selectedSegmentIndex;
    if (index < 0 || index > 2) index = 0;
    [defaults setObject:modes[index] forKey:@"m3.theme"];
    [defaults setBool:self.voiceSwitch.on forKey:@"m3.voiceEnabled"];
    [defaults setBool:self.headingSwitch.on forKey:@"m3.headingUp"];
    NSString *effective = M3EffectiveTheme(0, 0, NO);
    [defaults setObject:effective forKey:@"m3.effectiveTheme"];
    [self applyTheme];
    [[NSNotificationCenter defaultCenter] postNotificationName:M3ThemeDidChangeNotification object:nil];
}

- (BOOL)textFieldShouldReturn:(UITextField *)textField {
    [textField resignFirstResponder];
    [self save];
    return YES;
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return 7; }

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    if (section == 0) return 3;
    return 1;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    if (section == 2) return M3Text(@"settings.theme");
    return nil;
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    if (section == 3) return M3Text(@"settings.voiceFooter");
    if (section == 4) return M3Text(@"settings.attribution");
    return nil;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCellStyle style = indexPath.section == 5 ? UITableViewCellStyleSubtitle : UITableViewCellStyleDefault;
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:style reuseIdentifier:nil];
    cell.selectionStyle = UITableViewCellSelectionStyleNone;
    cell.textLabel.font = [M3Theme bodyFont];
    [M3Theme applyCell:cell];
    if (indexPath.section == 0 && indexPath.row == 0) {
        cell.textLabel.text = M3Text(@"settings.server");
        cell.accessoryView = self.serverField;
    } else if (indexPath.section == 0 && indexPath.row == 1) {
        cell.textLabel.text = M3Text(@"settings.password");
        cell.accessoryView = self.passwordField;
    } else if (indexPath.section == 0) {
        cell.selectionStyle = UITableViewCellSelectionStyleDefault;
        cell.textLabel.text = M3Text(@"settings.test");
        [cell.contentView addSubview:self.statusLabel];
        self.statusLabel.frame = CGRectMake(150, 6, MAX(cell.contentView.bounds.size.width - 160, 180), 36);
    } else if (indexPath.section == 1) {
        cell.textLabel.text = M3Text(@"settings.language");
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        cell.selectionStyle = UITableViewCellSelectionStyleDefault;
        cell.detailTextLabel.text = nil;
    } else if (indexPath.section == 2) {
        cell.textLabel.text = @"";
        if (!self.themeControl.superview) [cell.contentView addSubview:self.themeControl];
        self.themeControl.frame = CGRectMake(12, 10, 300, 32);
    } else if (indexPath.section == 3) {
        cell.textLabel.text = M3Text(@"settings.voice");
        cell.accessoryView = self.voiceSwitch;
    } else if (indexPath.section == 4) {
        cell.textLabel.text = M3Text(@"settings.heading");
        cell.accessoryView = self.headingSwitch;
    } else if (indexPath.section == 5) {
        cell.selectionStyle = UITableViewCellSelectionStyleDefault;
        cell.textLabel.text = M3Text(@"settings.clearCache");
        cell.textLabel.textColor = [M3Theme accentColor];
        cell.detailTextLabel.text = self.cacheStatus;
        cell.detailTextLabel.textColor = [M3Theme secondaryTextColor];
    } else {
        cell.selectionStyle = UITableViewCellSelectionStyleDefault;
        cell.textLabel.text = M3Text(@"settings.about");
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    }
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (indexPath.section == 0 && indexPath.row == 2) [self testConnection];
    if (indexPath.section == 1) {
        [self save];
        [self.navigationController pushViewController:[[M3LanguageViewController alloc] init] animated:YES];
    }
    if (indexPath.section == 5) {
        [[M3TileStore sharedStore] clearTileCache];
        self.cacheStatus = M3Text(@"settings.cacheCleared");
        [self.tableView reloadRowsAtIndexPaths:@[indexPath] withRowAnimation:UITableViewRowAnimationNone];
    }
    if (indexPath.section == 6) {
        [self.navigationController pushViewController:[[M3AboutViewController alloc] init] animated:YES];
    }
}

- (void)testConnection {
    [self save];
    self.statusLabel.text = M3Text(@"settings.test");
    if (![[M3APIClient sharedClient] hasServer]) {
        self.statusLabel.text = M3Text(@"settings.failed");
        return;
    }
    [[M3APIClient sharedClient] health:^(id json, NSError *error) {
        if (error || ![json isKindOfClass:[NSDictionary class]]) {
            self.statusLabel.text = M3Text(@"settings.failed");
            return;
        }
        self.statusLabel.text = [NSString stringWithFormat:M3Text(@"settings.connected"), json[@"version"] ?: @""];
    }];
}

- (CGFloat)tableView:(UITableView *)tableView heightForRowAtIndexPath:(NSIndexPath *)indexPath {
    return 52;
}

@end
