// Maps3 — yangrandeza — MIT License

#import "M3FavoritesViewController.h"
#import "M3Database.h"
#import "M3Locale.h"
#import "M3Theme.h"

@interface M3FavoritesViewController ()
@property (strong, nonatomic) NSArray *places;
@property (strong, nonatomic) NSArray *routes;
@end

@implementation M3FavoritesViewController

- (instancetype)init {
    self = [super initWithStyle:UITableViewStyleGrouped];
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = M3Text(@"fav.title");
    self.tableView.rowHeight = 60;
    [self reload];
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

- (void)tableView:(UITableView *)tableView willDisplayHeaderView:(UIView *)view forSection:(NSInteger)section {
    [M3Theme applySectionChrome:view];
}

- (void)tableView:(UITableView *)tableView willDisplayFooterView:(UIView *)view forSection:(NSInteger)section {
    [M3Theme applySectionChrome:view];
}

- (void)reload {
    self.places = [[M3Database sharedDatabase] favorites];
    self.routes = [[M3Database sharedDatabase] savedRoutes];
    [self.tableView reloadData];
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return 2; }

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    NSInteger count = section == 0 ? self.places.count : self.routes.count;
    return count > 0 ? count : 1;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    return section == 0 ? M3Text(@"fav.title") : M3Text(@"packs.routeName");
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"fav"];
    if (!cell) cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"fav"];
    NSArray *rows = indexPath.section == 0 ? self.places : self.routes;
    if (rows.count == 0) {
        cell.textLabel.text = indexPath.section == 0 ? M3Text(@"fav.empty") : M3Text(@"packs.noRoute");
        cell.detailTextLabel.text = @"";
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
        [M3Theme applyCell:cell];
        return cell;
    }
    NSDictionary *row = rows[indexPath.row];
    cell.textLabel.text = row[@"name"];
    cell.detailTextLabel.text = indexPath.section == 0 ? row[@"address"] : @"";
    cell.selectionStyle = UITableViewCellSelectionStyleDefault;
    [M3Theme applyCell:cell];
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    NSArray *rows = indexPath.section == 0 ? self.places : self.routes;
    if (indexPath.row >= (NSInteger)rows.count) return;
    if (indexPath.section == 0) {
        [self.delegate favoritesDidPickPlace:rows[indexPath.row]];
        return;
    }
    NSData *data = [rows[indexPath.row][@"json"] dataUsingEncoding:NSUTF8StringEncoding];
    id archive = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
    if ([archive isKindOfClass:[NSDictionary class]]) [self.delegate favoritesDidPickArchive:archive];
}

- (BOOL)tableView:(UITableView *)tableView canEditRowAtIndexPath:(NSIndexPath *)indexPath {
    NSArray *rows = indexPath.section == 0 ? self.places : self.routes;
    return indexPath.row < (NSInteger)rows.count;
}

- (void)tableView:(UITableView *)tableView commitEditingStyle:(UITableViewCellEditingStyle)editingStyle forRowAtIndexPath:(NSIndexPath *)indexPath {
    if (editingStyle != UITableViewCellEditingStyleDelete) return;
    if (indexPath.section == 0) [[M3Database sharedDatabase] removeFavorite:self.places[indexPath.row][@"id"]];
    else [[M3Database sharedDatabase] deleteRoute:self.routes[indexPath.row][@"id"]];
    [self reload];
}

@end
