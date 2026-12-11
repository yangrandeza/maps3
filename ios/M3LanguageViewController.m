// Maps3 — yangrandeza — MIT License

#import "M3LanguageViewController.h"
#import "M3Locale.h"
#import "M3Theme.h"

@implementation M3LanguageViewController

- (instancetype)init {
    self = [super initWithStyle:UITableViewStyleGrouped];
    if (self) self.title = M3Text(@"lang.title");
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.tableView.rowHeight = 52;
    [self applyTheme];
}

- (void)applyTheme {
    self.view.backgroundColor = [M3Theme baseColor];
    [M3Theme applyTableView:self.tableView];
    [M3Theme applyNavigationBar:self.navigationController.navigationBar];
    [self.tableView reloadData];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self applyTheme];
}

- (void)tableView:(UITableView *)tableView willDisplayFooterView:(UIView *)view forSection:(NSInteger)section {
    [M3Theme applySectionChrome:view];
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return M3LanguageChoices().count;
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    return M3Text(@"lang.footer");
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"lang"];
    if (!cell) cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"lang"];
    NSArray *choice = M3LanguageChoices()[indexPath.row];
    cell.textLabel.text = M3Text(choice[1]);
    cell.accessoryType = [M3AppLanguage() isEqualToString:choice[0]] ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
    [M3Theme applyCell:cell];
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    M3SetAppLanguage(M3LanguageChoices()[indexPath.row][0]);
    self.title = M3Text(@"lang.title");
    [tableView reloadData];
}

@end
