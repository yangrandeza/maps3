// Maps3 — yangrandeza — MIT License

#import "M3SearchViewController.h"
#import "M3APIClient.h"
#import "M3Database.h"
#import "M3Geo.h"
#import "M3Locale.h"
#import "M3Theme.h"
#import "M3TileStore.h"

@interface M3SearchViewController () <UISearchBarDelegate>
@property (strong, nonatomic) UISearchBar *searchBar;
@property (strong, nonatomic) NSArray *local;
@property (strong, nonatomic) NSArray *online;
@property (assign, nonatomic) NSInteger generation;
@property (strong, nonatomic) UILabel *emptyLabel;
@end

@implementation M3SearchViewController

- (instancetype)init {
    self = [super initWithStyle:UITableViewStylePlain];
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.local = @[];
    self.online = @[];
    self.tableView.rowHeight = 64;
    self.emptyLabel = [[UILabel alloc] initWithFrame:self.view.bounds];
    self.emptyLabel.textAlignment = NSTextAlignmentCenter;
    self.emptyLabel.font = [M3Theme bodyFont];
    self.emptyLabel.numberOfLines = 0;
    if (self.category.length) {
        self.title = M3Text([@"sidebar." stringByAppendingString:self.category]);
        [self loadCategory];
    } else {
        self.title = M3Text(@"search.title");
        self.searchBar = [[UISearchBar alloc] initWithFrame:CGRectMake(0, 0, 320, 44)];
        self.searchBar.delegate = self;
        self.searchBar.placeholder = M3Text(@"search.placeholder");
        self.searchBar.autocapitalizationType = UITextAutocapitalizationTypeNone;
        self.tableView.tableHeaderView = self.searchBar;
    }
    [self refreshEmpty];
    [self applyTheme];
}

- (void)applyTheme {
    self.view.backgroundColor = [M3Theme baseColor];
    [M3Theme applyTableView:self.tableView];
    [M3Theme applyNavigationBar:self.navigationController.navigationBar];
    [M3Theme applySearchBar:self.searchBar];
    self.emptyLabel.textColor = [M3Theme secondaryTextColor];
    [self.tableView reloadData];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self applyTheme];
}

- (void)tableView:(UITableView *)tableView willDisplayHeaderView:(UIView *)view forSection:(NSInteger)section {
    [M3Theme applySectionChrome:view];
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    if (!self.category.length) [self.searchBar becomeFirstResponder];
}

- (void)refreshEmpty {
    BOOL empty = self.local.count == 0 && self.online.count == 0;
    self.emptyLabel.text = self.category.length ? M3Text(@"cat.empty") : M3Text(@"search.empty");
    self.tableView.backgroundView = empty ? self.emptyLabel : nil;
}

- (void)loadCategory {
    self.local = [[M3TileStore sharedStore] placesInCategory:self.category latitude:self.origin.latitude longitude:self.origin.longitude radius:4000];
    [self.tableView reloadData];
    [self refreshEmpty];
    if (![[M3APIClient sharedClient] hasServer]) return;
    [[M3APIClient sharedClient] poisAtLatitude:self.origin.latitude longitude:self.origin.longitude category:self.category radius:4000 completion:^(id json, NSError *error) {
        if (error || ![json isKindOfClass:[NSDictionary class]]) return;
        self.online = [self tagged:json[@"results"]];
        [self.tableView reloadData];
        [self refreshEmpty];
    }];
}

- (NSArray *)tagged:(id)results {
    if (![results isKindOfClass:[NSArray class]]) return @[];
    NSMutableArray *rows = [NSMutableArray array];
    for (NSDictionary *place in results) {
        if (![place isKindOfClass:[NSDictionary class]]) continue;
        NSMutableDictionary *copy = [place mutableCopy];
        copy[@"source"] = @"online";
        [rows addObject:copy];
    }
    return rows;
}

- (void)searchBar:(UISearchBar *)searchBar textDidChange:(NSString *)searchText {
    self.local = [[M3TileStore sharedStore] search:searchText latitude:self.origin.latitude longitude:self.origin.longitude];
    [self.tableView reloadData];
    [self refreshEmpty];
    self.generation += 1;
    NSInteger token = self.generation;
    if (searchText.length < 2 || ![[M3APIClient sharedClient] hasServer]) {
        self.online = @[];
        [self.tableView reloadData];
        return;
    }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.35 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (token != self.generation) return;
        [[M3APIClient sharedClient] search:searchText latitude:self.origin.latitude longitude:self.origin.longitude limit:8 completion:^(id json, NSError *error) {
            if (token != self.generation || error || ![json isKindOfClass:[NSDictionary class]]) return;
            self.online = [self tagged:json[@"results"]];
            [self.tableView reloadData];
            [self refreshEmpty];
        }];
    });
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return 2; }

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return section == 0 ? self.local.count : self.online.count;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    if (section == 0 && self.local.count) return M3Text(@"search.sectionLocal");
    if (section == 1 && self.online.count) return M3Text(@"search.sectionOnline");
    return nil;
}

- (NSDictionary *)placeAt:(NSIndexPath *)indexPath {
    NSArray *source = indexPath.section == 0 ? self.local : self.online;
    if (indexPath.row >= (NSInteger)source.count) return nil;
    return source[indexPath.row];
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"place"];
    if (!cell) cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"place"];
    NSDictionary *place = [self placeAt:indexPath];
    cell.textLabel.text = [place[@"name"] length] ? place[@"name"] : place[@"address"];
    double meters = place[@"distance_m"] ? [place[@"distance_m"] doubleValue] : M3Haversine(self.origin.latitude, self.origin.longitude, [place[@"lat"] doubleValue], [place[@"lon"] doubleValue]);
    NSString *distance = M3FormatDistance(meters);
    NSString *address = [place[@"address"] isKindOfClass:[NSString class]] ? place[@"address"] : @"";
    cell.detailTextLabel.text = address.length ? [NSString stringWithFormat:@"%@ · %@", distance, address] : distance;
    cell.accessoryType = UITableViewCellAccessoryDetailButton;
    [M3Theme applyCell:cell];
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    NSDictionary *place = [self placeAt:indexPath];
    if (place) [self.delegate searchDidPickPlace:place];
}

- (void)tableView:(UITableView *)tableView accessoryButtonTappedForRowWithIndexPath:(NSIndexPath *)indexPath {
    NSDictionary *place = [self placeAt:indexPath];
    if (!place) return;
    [[M3Database sharedDatabase] addFavorite:place];
    UITableViewCell *cell = [tableView cellForRowAtIndexPath:indexPath];
    cell.detailTextLabel.text = M3Text(@"fav.saved");
}

@end
