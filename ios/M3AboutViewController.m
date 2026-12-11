// Maps3 — yangrandeza — MIT License

#import "M3AboutViewController.h"
#import "M3Locale.h"
#import "M3Theme.h"

@implementation M3AboutViewController

- (instancetype)init {
    self = [super initWithStyle:UITableViewStyleGrouped];
    if (self) self.title = M3Text(@"about.title");
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.tableView.rowHeight = 56;
    self.tableView.estimatedRowHeight = 56;
    [self applyTheme];
}

- (void)applyTheme {
    self.title = M3Text(@"about.title");
    self.view.backgroundColor = [M3Theme baseColor];
    [M3Theme applyTableView:self.tableView];
    [M3Theme applyNavigationBar:self.navigationController.navigationBar];
    [self.tableView reloadData];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self applyTheme];
}

- (void)tableView:(UITableView *)tableView willDisplayHeaderView:(UIView *)view forSection:(NSInteger)section {
    [M3Theme applySectionChrome:view];
}

- (NSArray *)sectionHeaders {
    return @[@"about.sectionApp", @"about.sectionMap", @"about.sectionSearch", @"about.sectionRoute", @"about.sectionIcons"];
}

- (NSArray *)sectionRows {
    return @[
        @[@"about.version", @"about.copyright", @"about.license", @"about.url"],
        @[@"about.osm", @"about.topo"],
        @[@"about.search"],
        @[@"about.osrm", @"about.astar"],
        @[@"about.lucide"]
    ];
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return (NSInteger)[self sectionRows].count;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return (NSInteger)[[self sectionRows][section] count];
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    return M3Text([self sectionHeaders][section]);
}

- (NSString *)textForKey:(NSString *)key {
    if ([key isEqualToString:@"about.version"]) {
        NSString *version = [[NSBundle mainBundle] objectForInfoDictionaryKey:@"CFBundleShortVersionString"];
        if (!version.length) version = @"1.2.2";
        return [NSString stringWithFormat:@"Maps3 v%@", version];
    }
    return M3Text(key);
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"about"];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"about"];
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
        cell.textLabel.numberOfLines = 0;
        cell.textLabel.font = [M3Theme bodyFont];
    }
    NSString *key = [self sectionRows][indexPath.section][indexPath.row];
    cell.textLabel.text = [self textForKey:key];
    [M3Theme applyCell:cell];
    return cell;
}

@end
