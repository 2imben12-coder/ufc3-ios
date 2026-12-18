#import "MiaoLauncher.h"

#import <Foundation/Foundation.h>
#import <QuartzCore/QuartzCore.h>
#import <UIKit/UIKit.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#include <cstdio>

static NSString* const kMiaoDiscordURL = @"https://discord.com/users/893716299014873088";
static NSString* const kMiaoCreditText = @"Port by Miaomiaocutene";

static NSString* const kPrefLang       = @"miao_ufc3_lang";       // @"vi" or @"en"
static NSString* const kPrefResScale   = @"miao_ufc3_res_scale";  // 1 (720p) or 2 (1080p)
static NSString* const kPrefFpsCap     = @"miao_ufc3_fps_cap";    // 30 or 60
static NSString* const kPrefVsync      = @"miao_ufc3_vsync";      // BOOL
static NSString* const kPrefRam6GB     = @"miao_ufc3_ram6gb";     // BOOL
static NSString* const kPrefThemePink  = @"miao_ufc3_theme_pink"; // 0 = Sakura Rose, 1 = Deep Sakura
static NSString* const kPrefModsMap    = @"miao_ufc3_mods_map";   // NSDictionary<NSString*, NSNumber*>

static UIColor* MiaoColor(uint32_t hex, CGFloat alpha) {
  return [UIColor colorWithRed:((hex >> 16) & 0xFF) / 255.0
                         green:((hex >> 8) & 0xFF) / 255.0
                          blue:(hex & 0xFF) / 255.0
                         alpha:alpha];
}

static UIImage* MiaoLoadAppIcon(void) {
  NSBundle* bundle = [NSBundle mainBundle];
  NSArray<NSString*>* names = @[
    @"AppIcon1024x1024",
    @"AppIcon83.5x83.5@2x",
    @"AppIcon60x60@3x",
    @"AppIcon60x60@2x"
  ];
  for (NSString* name in names) {
    NSString* path = [bundle pathForResource:name ofType:@"png"];
    if (path.length > 0) {
      UIImage* img = [UIImage imageWithContentsOfFile:path];
      if (img) return img;
    }
  }
  return [UIImage systemImageNamed:@"gamecontroller.fill"];
}

// ============================================================================
// MK11-style Sakura Segmented Pill Control (e.g. [720p | 1080p], [30 | 60 FPS])
// ============================================================================
@interface MiaoPillSegment : UIView
@property (nonatomic, copy) NSArray<NSString*>* titles;
@property (nonatomic, assign) NSInteger selectedIndex;
@property (nonatomic, copy) void (^onChange)(NSInteger index);
@property (nonatomic, strong) NSMutableArray<UIButton*>* buttons;
@property (nonatomic, strong) UIView* activePill;
- (instancetype)initWithTitles:(NSArray<NSString*>*)titles selectedIndex:(NSInteger)idx;
- (void)setSelectedIndex:(NSInteger)selectedIndex animated:(BOOL)animated;
@end

@implementation MiaoPillSegment

- (instancetype)initWithTitles:(NSArray<NSString*>*)titles selectedIndex:(NSInteger)idx {
  self = [super initWithFrame:CGRectZero];
  if (self) {
    _titles = [titles copy];
    _selectedIndex = idx;
    _buttons = [NSMutableArray array];

    self.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.22];
    self.layer.cornerRadius = 11.0;
    self.layer.borderWidth = 0.7;
    self.layer.borderColor = [UIColor colorWithRed:1.0 green:0.86 blue:0.93 alpha:0.28].CGColor;
    self.clipsToBounds = YES;

    _activePill = [[UIView alloc] initWithFrame:CGRectZero];
    _activePill.backgroundColor = MiaoColor(0xFF4D8D, 0.96);
    _activePill.layer.cornerRadius = 9.0;
    _activePill.layer.shadowColor = MiaoColor(0xFF4D8D, 1.0).CGColor;
    _activePill.layer.shadowOpacity = 0.45;
    _activePill.layer.shadowRadius = 6.0;
    _activePill.layer.shadowOffset = CGSizeZero;
    [self addSubview:_activePill];

    UIStackView* stack = [[UIStackView alloc] init];
    stack.axis = UILayoutConstraintAxisHorizontal;
    stack.distribution = UIStackViewDistributionFillEqually;
    stack.spacing = 2.0;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [self addSubview:stack];

    [NSLayoutConstraint activateConstraints:@[
      [stack.topAnchor constraintEqualToAnchor:self.topAnchor constant:2.0],
      [stack.bottomAnchor constraintEqualToAnchor:self.bottomAnchor constant:-2.0],
      [stack.leadingAnchor constraintEqualToAnchor:self.leadingAnchor constant:2.0],
      [stack.trailingAnchor constraintEqualToAnchor:self.trailingAnchor constant:-2.0],
    ]];

    for (NSInteger i = 0; i < (NSInteger)titles.count; i++) {
      UIButton* btn = [UIButton buttonWithType:UIButtonTypeSystem];
      btn.tag = i;
      [btn setTitle:titles[i] forState:UIControlStateNormal];
      btn.titleLabel.font = [UIFont systemFontOfSize:13.0 weight:UIFontWeightSemibold];
      btn.titleLabel.adjustsFontSizeToFitWidth = YES;
      btn.titleLabel.minimumScaleFactor = 0.8;
      [btn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
      btn.contentEdgeInsets = UIEdgeInsetsMake(0, 12, 0, 12);
      [btn addTarget:self action:@selector(handleTap:) forControlEvents:UIControlEventTouchUpInside];
      [stack addArrangedSubview:btn];
      [_buttons addObject:btn];
    }
    [self updateButtonStyles];
  }
  return self;
}

- (void)layoutSubviews {
  [super layoutSubviews];
  if (self.buttons.count == 0) return;
  NSInteger idx = MAX(0, MIN(self.selectedIndex, (NSInteger)self.buttons.count - 1));
  CGFloat inset = 2.0;
  CGFloat w = (self.bounds.size.width - inset * 2.0) / (CGFloat)self.buttons.count;
  CGFloat h = self.bounds.size.height - inset * 2.0;
  self.activePill.frame = CGRectMake(inset + w * idx, inset, w, h);
}

- (void)updateButtonStyles {
  for (NSInteger i = 0; i < (NSInteger)self.buttons.count; i++) {
    BOOL active = (i == self.selectedIndex);
    [self.buttons[i] setTitleColor:active
                                       ? [UIColor whiteColor]
                                       : [UIColor colorWithRed:1.0 green:0.93 blue:0.96 alpha:0.78]
                          forState:UIControlStateNormal];
  }
}

- (void)setSelectedIndex:(NSInteger)selectedIndex animated:(BOOL)animated {
  _selectedIndex = selectedIndex;
  [self updateButtonStyles];
  if (animated) {
    [UIView animateWithDuration:0.22
                          delay:0
         usingSpringWithDamping:0.82
          initialSpringVelocity:0.6
                        options:UIViewAnimationOptionCurveEaseOut
                     animations:^{
                       [self setNeedsLayout];
                       [self layoutIfNeeded];
                     }
                     completion:nil];
  } else {
    [self setNeedsLayout];
  }
}

- (void)handleTap:(UIButton*)sender {
  if (sender.tag == self.selectedIndex) return;
  [self setSelectedIndex:sender.tag animated:YES];
  if (self.onChange) self.onChange(sender.tag);
}

@end

// ============================================================================
// MK11-style Liquid Glass Row Container
// ============================================================================
@interface MiaoGlassRow : UIView <UIGestureRecognizerDelegate>
@property (nonatomic, strong) UIVisualEffectView* blurView;
@property (nonatomic, strong) UIView* tintOverlay;
@property (nonatomic, strong) UIImageView* iconView;
@property (nonatomic, strong) UILabel* titleLabel;
@property (nonatomic, strong) UIButton* infoButton;
@property (nonatomic, strong) UIView* accessoryContainer;
@property (nonatomic, copy) void (^onInfoTapped)(void);
@property (nonatomic, copy) void (^onRowTapped)(void);
- (instancetype)initWithSymbol:(NSString*)symbolName
                         title:(NSString*)title
                      hasInfo:(BOOL)hasInfo;
@end

@implementation MiaoGlassRow

- (instancetype)initWithSymbol:(NSString*)symbolName
                         title:(NSString*)title
                      hasInfo:(BOOL)hasInfo {
  self = [super initWithFrame:CGRectZero];
  if (self) {
    self.translatesAutoresizingMaskIntoConstraints = NO;
    self.layer.cornerRadius = 15.0;
    self.clipsToBounds = YES;
    self.layer.borderWidth = 0.85;
    self.layer.borderColor = [UIColor colorWithRed:1.0 green:0.88 blue:0.94 alpha:0.38].CGColor;

    UIBlurEffect* blur = [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemUltraThinMaterialDark];
    _blurView = [[UIVisualEffectView alloc] initWithEffect:blur];
    _blurView.translatesAutoresizingMaskIntoConstraints = NO;
    _blurView.userInteractionEnabled = NO;
    [self addSubview:_blurView];

    _tintOverlay = [[UIView alloc] init];
    _tintOverlay.translatesAutoresizingMaskIntoConstraints = NO;
    _tintOverlay.backgroundColor = [UIColor colorWithRed:1.0 green:0.68 blue:0.84 alpha:0.13];
    _tintOverlay.userInteractionEnabled = NO;
    [self addSubview:_tintOverlay];

    UIImageSymbolConfiguration* cfg =
        [UIImageSymbolConfiguration configurationWithPointSize:16.0 weight:UIImageSymbolWeightMedium];
    _iconView = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:symbolName withConfiguration:cfg]];
    _iconView.tintColor = [UIColor colorWithRed:1.0 green:0.90 blue:0.95 alpha:0.92];
    _iconView.contentMode = UIViewContentModeScaleAspectFit;
    _iconView.translatesAutoresizingMaskIntoConstraints = NO;

    _titleLabel = [[UILabel alloc] init];
    _titleLabel.text = title;
    _titleLabel.font = [UIFont systemFontOfSize:15.0 weight:UIFontWeightMedium];
    _titleLabel.textColor = [UIColor whiteColor];
    _titleLabel.translatesAutoresizingMaskIntoConstraints = NO;

    _accessoryContainer = [[UIView alloc] init];
    _accessoryContainer.translatesAutoresizingMaskIntoConstraints = NO;

    [self addSubview:_iconView];
    [self addSubview:_titleLabel];
    [self addSubview:_accessoryContainer];

    NSMutableArray<NSLayoutConstraint*>* constraints = [NSMutableArray arrayWithArray:@[
      [self.heightAnchor constraintEqualToConstant:48.0],
      [_blurView.topAnchor constraintEqualToAnchor:self.topAnchor],
      [_blurView.bottomAnchor constraintEqualToAnchor:self.bottomAnchor],
      [_blurView.leadingAnchor constraintEqualToAnchor:self.leadingAnchor],
      [_blurView.trailingAnchor constraintEqualToAnchor:self.trailingAnchor],

      [_tintOverlay.topAnchor constraintEqualToAnchor:self.topAnchor],
      [_tintOverlay.bottomAnchor constraintEqualToAnchor:self.bottomAnchor],
      [_tintOverlay.leadingAnchor constraintEqualToAnchor:self.leadingAnchor],
      [_tintOverlay.trailingAnchor constraintEqualToAnchor:self.trailingAnchor],

      [_iconView.leadingAnchor constraintEqualToAnchor:self.leadingAnchor constant:15.0],
      [_iconView.centerYAnchor constraintEqualToAnchor:self.centerYAnchor],
      [_iconView.widthAnchor constraintEqualToConstant:22.0],
      [_iconView.heightAnchor constraintEqualToConstant:22.0],

      [_titleLabel.leadingAnchor constraintEqualToAnchor:_iconView.trailingAnchor constant:10.0],
      [_titleLabel.centerYAnchor constraintEqualToAnchor:self.centerYAnchor],

      [_accessoryContainer.trailingAnchor constraintEqualToAnchor:self.trailingAnchor constant:-14.0],
      [_accessoryContainer.centerYAnchor constraintEqualToAnchor:self.centerYAnchor],
    ]];

    if (hasInfo) {
      UIImageSymbolConfiguration* infoCfg =
          [UIImageSymbolConfiguration configurationWithPointSize:14.0 weight:UIImageSymbolWeightRegular];
      _infoButton = [UIButton buttonWithType:UIButtonTypeSystem];
      [_infoButton setImage:[UIImage systemImageNamed:@"info.circle" withConfiguration:infoCfg]
                   forState:UIControlStateNormal];
      _infoButton.tintColor = [UIColor colorWithRed:1.0 green:0.88 blue:0.94 alpha:0.70];
      _infoButton.translatesAutoresizingMaskIntoConstraints = NO;
      [_infoButton addTarget:self action:@selector(handleInfoTap) forControlEvents:UIControlEventTouchUpInside];
      [self addSubview:_infoButton];
      [constraints addObjectsFromArray:@[
        [_infoButton.leadingAnchor constraintEqualToAnchor:_titleLabel.trailingAnchor constant:6.0],
        [_infoButton.centerYAnchor constraintEqualToAnchor:self.centerYAnchor],
        [_infoButton.widthAnchor constraintEqualToConstant:24.0],
        [_infoButton.heightAnchor constraintEqualToConstant:24.0],
        [_accessoryContainer.leadingAnchor constraintGreaterThanOrEqualToAnchor:_infoButton.trailingAnchor constant:8.0],
      ]];
    } else {
      [constraints addObject:[_accessoryContainer.leadingAnchor
                                 constraintGreaterThanOrEqualToAnchor:_titleLabel.trailingAnchor
                                                             constant:8.0]];
    }

    [NSLayoutConstraint activateConstraints:constraints];

    UITapGestureRecognizer* tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(handleRowTap)];
    tap.cancelsTouchesInView = NO;
    tap.delegate = self;
    [self addGestureRecognizer:tap];
  }
  return self;
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer*)gestureRecognizer shouldReceiveTouch:(UITouch*)touch {
  (void)gestureRecognizer;
  UIView* v = touch.view;
  while (v && v != self) {
    if ([v isKindOfClass:[UIControl class]] || [v isKindOfClass:[MiaoPillSegment class]]) {
      return NO;
    }
    v = v.superview;
  }
  return self.onRowTapped != nil;
}

- (void)handleInfoTap {
  if (self.onInfoTapped) self.onInfoTapped();
}

- (void)handleRowTap {
  if (!self.onRowTapped) return;
  [UIView animateWithDuration:0.10 animations:^{
    self.tintOverlay.backgroundColor = [UIColor colorWithRed:1.0 green:0.75 blue:0.88 alpha:0.28];
  } completion:^(BOOL finished) {
    (void)finished;
    [UIView animateWithDuration:0.18 animations:^{
      self.tintOverlay.backgroundColor = [UIColor colorWithRed:1.0 green:0.68 blue:0.84 alpha:0.13];
    }];
  }];
  self.onRowTapped();
}

@end

// ============================================================================
// Frosted Glass Log Viewer Sheet
// ============================================================================
@interface MiaoLogSheetVC : UIViewController
@property (nonatomic, copy) NSString* logPath;
@property (nonatomic, assign) BOOL isVI;
@property (nonatomic, strong) UITextView* textView;
@end

@implementation MiaoLogSheetVC

- (UIInterfaceOrientationMask)supportedInterfaceOrientations {
  return UIInterfaceOrientationMaskLandscape;
}

- (BOOL)prefersStatusBarHidden {
  return YES;
}

- (void)viewDidLoad {
  [super viewDidLoad];
  self.view.backgroundColor = MiaoColor(0x1C0E18, 1.0);

  UILabel* title = [[UILabel alloc] init];
  title.text = @"miaoufc3.log";
  title.font = [UIFont systemFontOfSize:17.0 weight:UIFontWeightBold];
  title.textColor = [UIColor whiteColor];
  title.translatesAutoresizingMaskIntoConstraints = NO;

  UIButton* copyBtn = [UIButton buttonWithType:UIButtonTypeSystem];
  [copyBtn setTitle:(self.isVI ? @"Sao chép" : @"Copy") forState:UIControlStateNormal];
  copyBtn.titleLabel.font = [UIFont systemFontOfSize:14.0 weight:UIFontWeightSemibold];
  [copyBtn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
  copyBtn.backgroundColor = MiaoColor(0xFF4D8D, 0.90);
  copyBtn.layer.cornerRadius = 10.0;
  copyBtn.contentEdgeInsets = UIEdgeInsetsMake(6, 14, 6, 14);
  copyBtn.translatesAutoresizingMaskIntoConstraints = NO;
  [copyBtn addTarget:self action:@selector(copyLog) forControlEvents:UIControlEventTouchUpInside];

  UIButton* shareBtn = [UIButton buttonWithType:UIButtonTypeSystem];
  [shareBtn setTitle:(self.isVI ? @"Chia sẻ" : @"Share") forState:UIControlStateNormal];
  shareBtn.titleLabel.font = [UIFont systemFontOfSize:14.0 weight:UIFontWeightSemibold];
  [shareBtn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
  shareBtn.backgroundColor = [UIColor colorWithRed:1.0 green:0.75 blue:0.88 alpha:0.22];
  shareBtn.layer.cornerRadius = 10.0;
  shareBtn.contentEdgeInsets = UIEdgeInsetsMake(6, 14, 6, 14);
  shareBtn.translatesAutoresizingMaskIntoConstraints = NO;
  [shareBtn addTarget:self action:@selector(shareLog) forControlEvents:UIControlEventTouchUpInside];

  UIButton* closeBtn = [UIButton buttonWithType:UIButtonTypeSystem];
  [closeBtn setTitle:(self.isVI ? @"Đóng" : @"Done") forState:UIControlStateNormal];
  closeBtn.titleLabel.font = [UIFont systemFontOfSize:14.0 weight:UIFontWeightSemibold];
  [closeBtn setTitleColor:MiaoColor(0xFF9BC1, 1.0) forState:UIControlStateNormal];
  closeBtn.translatesAutoresizingMaskIntoConstraints = NO;
  [closeBtn addTarget:self action:@selector(dismissSelf) forControlEvents:UIControlEventTouchUpInside];

  self.textView = [[UITextView alloc] init];
  self.textView.editable = NO;
  self.textView.font = [UIFont monospacedSystemFontOfSize:12.0 weight:UIFontWeightRegular];
  self.textView.textColor = MiaoColor(0xFFEAF2, 1.0);
  self.textView.backgroundColor = MiaoColor(0x130910, 1.0);
  self.textView.layer.cornerRadius = 14.0;
  self.textView.layer.borderWidth = 0.8;
  self.textView.layer.borderColor = [UIColor colorWithRed:1.0 green:0.72 blue:0.86 alpha:0.28].CGColor;
  self.textView.textContainerInset = UIEdgeInsetsMake(12, 12, 12, 12);
  self.textView.translatesAutoresizingMaskIntoConstraints = NO;

  NSString* content = [NSString stringWithContentsOfFile:self.logPath encoding:NSUTF8StringEncoding error:nil];
  self.textView.text = content.length > 0
                           ? content
                           : (self.isVI ? @"(Chưa có nội dung trong miaoufc3.log)" : @"(miaoufc3.log is empty)");

  [self.view addSubview:title];
  [self.view addSubview:copyBtn];
  [self.view addSubview:shareBtn];
  [self.view addSubview:closeBtn];
  [self.view addSubview:self.textView];

  UILayoutGuide* safe = self.view.safeAreaLayoutGuide;
  [NSLayoutConstraint activateConstraints:@[
    [title.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:20.0],
    [title.topAnchor constraintEqualToAnchor:safe.topAnchor constant:16.0],

    [closeBtn.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-20.0],
    [closeBtn.centerYAnchor constraintEqualToAnchor:title.centerYAnchor],

    [shareBtn.trailingAnchor constraintEqualToAnchor:closeBtn.leadingAnchor constant:-12.0],
    [shareBtn.centerYAnchor constraintEqualToAnchor:title.centerYAnchor],

    [copyBtn.trailingAnchor constraintEqualToAnchor:shareBtn.leadingAnchor constant:-8.0],
    [copyBtn.centerYAnchor constraintEqualToAnchor:title.centerYAnchor],

    [self.textView.topAnchor constraintEqualToAnchor:title.bottomAnchor constant:14.0],
    [self.textView.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:20.0],
    [self.textView.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-20.0],
    [self.textView.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor constant:-16.0],
  ]];
}

- (void)copyLog {
  [UIPasteboard generalPasteboard].string = self.textView.text ?: @"";
}

- (void)shareLog {
  NSURL* url = [NSURL fileURLWithPath:self.logPath];
  NSArray* items = [[NSFileManager defaultManager] fileExistsAtPath:self.logPath]
                       ? @[url]
                       : @[self.textView.text ?: @""];
  UIActivityViewController* avc = [[UIActivityViewController alloc] initWithActivityItems:items
                                                                    applicationActivities:nil];
  avc.popoverPresentationController.sourceView = self.view;
  avc.popoverPresentationController.sourceRect = CGRectMake(self.view.bounds.size.width * 0.5, 44, 1, 1);
  [self presentViewController:avc animated:YES completion:nil];
}

- (void)dismissSelf {
  [self dismissViewControllerAnimated:YES completion:nil];
}

@end

// ============================================================================
// Main MK11-Style Sakura Pink Liquid Glass Landscape Launcher
// ============================================================================
@interface MiaoLauncherViewController : UIViewController <UIDocumentPickerDelegate>
@property (nonatomic, copy) NSString* docsDir;
@property (nonatomic, copy) NSString* lastError;
@property (nonatomic, copy) void (^onPlayTapped)(void);

// Background layers
@property (nonatomic, strong) UIImageView* bgImageView;
@property (nonatomic, strong) CAGradientLayer* sakuraGradient;

// Left hero column
@property (nonatomic, strong) UILabel* titleLabel;
@property (nonatomic, strong) UILabel* subtitleLabel;
@property (nonatomic, strong) UIButton* playButton;
@property (nonatomic, strong) CAGradientLayer* playGradient;
@property (nonatomic, strong) UIButton* statusBadge;

// Right settings column
@property (nonatomic, strong) UIScrollView* rightScroll;
@property (nonatomic, strong) UIStackView* rowsStack;

// Dynamic labels & controls for live EN/VI refresh
@property (nonatomic, strong) MiaoGlassRow* rowRes;
@property (nonatomic, strong) MiaoGlassRow* rowFps;
@property (nonatomic, strong) MiaoGlassRow* rowLang;
@property (nonatomic, strong) MiaoGlassRow* rowTheme;
@property (nonatomic, strong) MiaoGlassRow* rowRam;
@property (nonatomic, strong) MiaoGlassRow* rowVsync;
@property (nonatomic, strong) MiaoGlassRow* rowAssets;
@property (nonatomic, strong) MiaoGlassRow* rowMods;
@property (nonatomic, strong) MiaoGlassRow* rowLog;
@property (nonatomic, strong) MiaoGlassRow* rowDiscord;

@property (nonatomic, strong) MiaoPillSegment* segRes;
@property (nonatomic, strong) MiaoPillSegment* segFps;
@property (nonatomic, strong) MiaoPillSegment* segTheme;
@property (nonatomic, strong) UIButton* langMenuButton;
@property (nonatomic, strong) UISwitch* ramSwitch;
@property (nonatomic, strong) UISwitch* vsyncSwitch;
@property (nonatomic, strong) UILabel* assetsValueLabel;
@property (nonatomic, strong) UILabel* modsValueLabel;
@property (nonatomic, strong) UILabel* logValueLabel;
@property (nonatomic, strong) UILabel* discordValueLabel;

@property (nonatomic, assign) BOOL pickingModFolder;
@end

@implementation MiaoLauncherViewController

- (UIInterfaceOrientationMask)supportedInterfaceOrientations {
  return UIInterfaceOrientationMaskLandscape;
}

- (BOOL)prefersStatusBarHidden {
  return YES;
}

- (BOOL)prefersHomeIndicatorAutoHidden {
  return YES;
}

- (BOOL)isVI {
  NSString* lang = [[NSUserDefaults standardUserDefaults] stringForKey:kPrefLang];
  if (!lang) return YES; // Default Vietnamese
  return [lang isEqualToString:@"vi"];
}

- (NSString*)T:(NSString*)vi en:(NSString*)en {
  return [self isVI] ? vi : en;
}

- (void)ensureDefaults {
  NSUserDefaults* d = [NSUserDefaults standardUserDefaults];
  if (![d objectForKey:kPrefLang])      [d setObject:@"vi" forKey:kPrefLang];
  if (![d objectForKey:kPrefResScale])  [d setInteger:1 forKey:kPrefResScale];
  if (![d objectForKey:kPrefFpsCap])    [d setInteger:60 forKey:kPrefFpsCap];
  if (![d objectForKey:kPrefVsync])     [d setBool:YES forKey:kPrefVsync];
  if (![d objectForKey:kPrefRam6GB])    [d setBool:YES forKey:kPrefRam6GB];
  if (![d objectForKey:kPrefThemePink]) [d setInteger:0 forKey:kPrefThemePink];

  NSFileManager* fm = [NSFileManager defaultManager];
  [fm createDirectoryAtPath:[self.docsDir stringByAppendingPathComponent:@"assets"]
      withIntermediateDirectories:YES attributes:nil error:nil];
  [fm createDirectoryAtPath:[self.docsDir stringByAppendingPathComponent:@"mods"]
      withIntermediateDirectories:YES attributes:nil error:nil];
}

- (BOOL)hasValidAssets {
  NSString* xexPath = [[self.docsDir stringByAppendingPathComponent:@"assets"]
      stringByAppendingPathComponent:@"default.xex"];
  return [[NSFileManager defaultManager] fileExistsAtPath:xexPath];
}

- (NSArray<NSString*>*)listModFolders {
  NSString* modsDir = [self.docsDir stringByAppendingPathComponent:@"mods"];
  NSArray<NSString*>* items = [[NSFileManager defaultManager] contentsOfDirectoryAtPath:modsDir error:nil];
  NSMutableArray<NSString*>* result = [NSMutableArray array];
  for (NSString* name in items) {
    if ([name hasPrefix:@"."]) continue;
    [result addObject:name];
  }
  [result sortUsingSelector:@selector(localizedCaseInsensitiveCompare:)];
  return result;
}

- (NSInteger)enabledModsCount {
  NSDictionary* map = [[NSUserDefaults standardUserDefaults] dictionaryForKey:kPrefModsMap] ?: @{};
  NSInteger count = 0;
  for (NSString* mod in [self listModFolders]) {
    if ([map[mod] boolValue]) count++;
  }
  return count;
}

- (void)viewDidLoad {
  [super viewDidLoad];
  [self ensureDefaults];
  [self buildBackground];
  [self buildSplitLayout];
  [self applyThemeColors];
  [self refreshLocalizedTexts];
}

- (void)viewDidLayoutSubviews {
  [super viewDidLayoutSubviews];
  self.sakuraGradient.frame = self.view.bounds;
  self.playGradient.frame = self.playButton.bounds;
}

- (void)buildBackground {
  self.view.backgroundColor = MiaoColor(0x280D1F, 1.0);

  self.bgImageView = [[UIImageView alloc] initWithImage:MiaoLoadAppIcon()];
  self.bgImageView.contentMode = UIViewContentModeScaleAspectFill;
  self.bgImageView.clipsToBounds = YES;
  self.bgImageView.translatesAutoresizingMaskIntoConstraints = NO;
  [self.view addSubview:self.bgImageView];

  // Soft frosted blur over the artwork (MK11 blurred backdrop aesthetic)
  UIBlurEffect* bgBlur = [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemThinMaterialDark];
  UIVisualEffectView* blurView = [[UIVisualEffectView alloc] initWithEffect:bgBlur];
  blurView.translatesAutoresizingMaskIntoConstraints = NO;
  [self.view addSubview:blurView];

  // Sakura pink atmospheric gradient overlay
  UIView* gradHost = [[UIView alloc] init];
  gradHost.translatesAutoresizingMaskIntoConstraints = NO;
  gradHost.userInteractionEnabled = NO;
  [self.view addSubview:gradHost];

  self.sakuraGradient = [CAGradientLayer layer];
  self.sakuraGradient.startPoint = CGPointMake(0.0, 0.0);
  self.sakuraGradient.endPoint = CGPointMake(1.0, 1.0);
  [gradHost.layer addSublayer:self.sakuraGradient];

  [NSLayoutConstraint activateConstraints:@[
    [self.bgImageView.topAnchor constraintEqualToAnchor:self.view.topAnchor constant:-24.0],
    [self.bgImageView.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor constant:24.0],
    [self.bgImageView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:-24.0],
    [self.bgImageView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:24.0],

    [blurView.topAnchor constraintEqualToAnchor:self.view.topAnchor],
    [blurView.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
    [blurView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
    [blurView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],

    [gradHost.topAnchor constraintEqualToAnchor:self.view.topAnchor],
    [gradHost.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
    [gradHost.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
    [gradHost.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
  ]];
}

- (void)applyThemeColors {
  NSInteger theme = [[NSUserDefaults standardUserDefaults] integerForKey:kPrefThemePink];
  if (theme == 0) {
    // Sakura Pink Blush (bright rose-pink atmospheric glow)
    self.sakuraGradient.colors = @[
      (id)MiaoColor(0xFF7EB3, 0.56).CGColor,
      (id)MiaoColor(0xD84888, 0.44).CGColor,
      (id)MiaoColor(0x3D122C, 0.68).CGColor,
    ];
    self.sakuraGradient.locations = @[@0.0, @0.48, @1.0];
  } else {
    // Deep Sakura Night (moody dark plum-pink glass)
    self.sakuraGradient.colors = @[
      (id)MiaoColor(0x7A1E4E, 0.58).CGColor,
      (id)MiaoColor(0x381028, 0.68).CGColor,
      (id)MiaoColor(0x140712, 0.82).CGColor,
    ];
    self.sakuraGradient.locations = @[@0.0, @0.50, @1.0];
  }
}

- (void)buildSplitLayout {
  UILayoutGuide* safe = self.view.safeAreaLayoutGuide;

  // ===================== LEFT HERO COLUMN (MK11 Style) =====================
  UIView* leftContainer = [[UIView alloc] init];
  leftContainer.translatesAutoresizingMaskIntoConstraints = NO;
  [self.view addSubview:leftContainer];

  UIStackView* heroStack = [[UIStackView alloc] init];
  heroStack.axis = UILayoutConstraintAxisVertical;
  heroStack.alignment = UIStackViewAlignmentCenter;
  heroStack.spacing = 10.0;
  heroStack.translatesAutoresizingMaskIntoConstraints = NO;
  [leftContainer addSubview:heroStack];

  // App Icon with soft pink shadow & specular rim
  UIView* iconShadowWrap = [[UIView alloc] init];
  iconShadowWrap.translatesAutoresizingMaskIntoConstraints = NO;
  iconShadowWrap.layer.shadowColor = MiaoColor(0x280618, 1.0).CGColor;
  iconShadowWrap.layer.shadowOpacity = 0.52;
  iconShadowWrap.layer.shadowRadius = 18.0;
  iconShadowWrap.layer.shadowOffset = CGSizeMake(0, 8);

  UIImageView* iconView = [[UIImageView alloc] initWithImage:MiaoLoadAppIcon()];
  iconView.contentMode = UIViewContentModeScaleAspectFill;
  iconView.layer.cornerRadius = 24.0;
  iconView.clipsToBounds = YES;
  iconView.layer.borderWidth = 1.2;
  iconView.layer.borderColor = [UIColor colorWithRed:1.0 green:0.90 blue:0.95 alpha:0.55].CGColor;
  iconView.translatesAutoresizingMaskIntoConstraints = NO;
  [iconShadowWrap addSubview:iconView];

  [NSLayoutConstraint activateConstraints:@[
    [iconShadowWrap.widthAnchor constraintEqualToConstant:104.0],
    [iconShadowWrap.heightAnchor constraintEqualToConstant:104.0],
    [iconView.topAnchor constraintEqualToAnchor:iconShadowWrap.topAnchor],
    [iconView.bottomAnchor constraintEqualToAnchor:iconShadowWrap.bottomAnchor],
    [iconView.leadingAnchor constraintEqualToAnchor:iconShadowWrap.leadingAnchor],
    [iconView.trailingAnchor constraintEqualToAnchor:iconShadowWrap.trailingAnchor],
  ]];

  self.titleLabel = [[UILabel alloc] init];
  self.titleLabel.text = @"UFC Undisputed 3";
  self.titleLabel.font = [UIFont systemFontOfSize:24.0 weight:UIFontWeightBold];
  self.titleLabel.textColor = [UIColor whiteColor];
  self.titleLabel.textAlignment = NSTextAlignmentCenter;
  self.titleLabel.adjustsFontSizeToFitWidth = YES;
  self.titleLabel.minimumScaleFactor = 0.72;
  self.titleLabel.layer.shadowColor = [UIColor blackColor].CGColor;
  self.titleLabel.layer.shadowOpacity = 0.35;
  self.titleLabel.layer.shadowRadius = 6.0;
  self.titleLabel.layer.shadowOffset = CGSizeMake(0, 2);

  self.subtitleLabel = [[UILabel alloc] init];
  self.subtitleLabel.text = kMiaoCreditText;
  self.subtitleLabel.font = [UIFont systemFontOfSize:13.0 weight:UIFontWeightMedium];
  self.subtitleLabel.textColor = [UIColor colorWithRed:1.0 green:0.91 blue:0.95 alpha:0.90];
  self.subtitleLabel.textAlignment = NSTextAlignmentCenter;

  // Big MK11-style Sakura Pink Pill Play Button
  self.playButton = [UIButton buttonWithType:UIButtonTypeCustom];
  self.playButton.translatesAutoresizingMaskIntoConstraints = NO;
  self.playButton.layer.cornerRadius = 24.0;
  self.playButton.clipsToBounds = YES;
  self.playButton.titleLabel.font = [UIFont systemFontOfSize:17.0 weight:UIFontWeightBold];
  [self.playButton setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];

  self.playGradient = [CAGradientLayer layer];
  self.playGradient.colors = @[
    (id)MiaoColor(0xFF3E84, 1.0).CGColor,
    (id)MiaoColor(0xFF74AD, 1.0).CGColor,
  ];
  self.playGradient.startPoint = CGPointMake(0.0, 0.5);
  self.playGradient.endPoint = CGPointMake(1.0, 0.5);
  [self.playButton.layer insertSublayer:self.playGradient atIndex:0];

  UIView* playShadowWrap = [[UIView alloc] init];
  playShadowWrap.translatesAutoresizingMaskIntoConstraints = NO;
  playShadowWrap.layer.shadowColor = MiaoColor(0xFF3E84, 1.0).CGColor;
  playShadowWrap.layer.shadowOpacity = 0.55;
  playShadowWrap.layer.shadowRadius = 14.0;
  playShadowWrap.layer.shadowOffset = CGSizeMake(0, 6);
  [playShadowWrap addSubview:self.playButton];

  [self.playButton addTarget:self action:@selector(playDown) forControlEvents:UIControlEventTouchDown];
  [self.playButton addTarget:self action:@selector(playUp) forControlEvents:UIControlEventTouchUpOutside | UIControlEventTouchCancel];
  [self.playButton addTarget:self action:@selector(handlePlayTapped) forControlEvents:UIControlEventTouchUpInside];

  [NSLayoutConstraint activateConstraints:@[
    [playShadowWrap.widthAnchor constraintEqualToConstant:206.0],
    [playShadowWrap.heightAnchor constraintEqualToConstant:48.0],
    [self.playButton.topAnchor constraintEqualToAnchor:playShadowWrap.topAnchor],
    [self.playButton.bottomAnchor constraintEqualToAnchor:playShadowWrap.bottomAnchor],
    [self.playButton.leadingAnchor constraintEqualToAnchor:playShadowWrap.leadingAnchor],
    [self.playButton.trailingAnchor constraintEqualToAnchor:playShadowWrap.trailingAnchor],
  ]];

  // Compact translucent status badge below Play
  self.statusBadge = [UIButton buttonWithType:UIButtonTypeSystem];
  self.statusBadge.titleLabel.font = [UIFont systemFontOfSize:12.0 weight:UIFontWeightSemibold];
  self.statusBadge.titleLabel.adjustsFontSizeToFitWidth = YES;
  self.statusBadge.contentEdgeInsets = UIEdgeInsetsMake(5, 12, 5, 12);
  self.statusBadge.layer.cornerRadius = 12.0;
  self.statusBadge.layer.borderWidth = 0.7;
  self.statusBadge.layer.borderColor = [UIColor colorWithRed:1.0 green:0.88 blue:0.94 alpha:0.35].CGColor;
  self.statusBadge.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.26];
  [self.statusBadge addTarget:self action:@selector(handleStatusBadgeTap) forControlEvents:UIControlEventTouchUpInside];

  [heroStack addArrangedSubview:iconShadowWrap];
  [heroStack setCustomSpacing:12.0 afterView:iconShadowWrap];
  [heroStack addArrangedSubview:self.titleLabel];
  [heroStack setCustomSpacing:3.0 afterView:self.titleLabel];
  [heroStack addArrangedSubview:self.subtitleLabel];
  [heroStack setCustomSpacing:16.0 afterView:self.subtitleLabel];
  [heroStack addArrangedSubview:playShadowWrap];
  [heroStack setCustomSpacing:10.0 afterView:playShadowWrap];
  [heroStack addArrangedSubview:self.statusBadge];

  [NSLayoutConstraint activateConstraints:@[
    [heroStack.centerXAnchor constraintEqualToAnchor:leftContainer.centerXAnchor],
    [heroStack.centerYAnchor constraintEqualToAnchor:leftContainer.centerYAnchor],
    [heroStack.leadingAnchor constraintGreaterThanOrEqualToAnchor:leftContainer.leadingAnchor constant:8.0],
    [heroStack.trailingAnchor constraintLessThanOrEqualToAnchor:leftContainer.trailingAnchor constant:-8.0],
  ]];

  // ===================== RIGHT LIQUID GLASS SETTINGS COLUMN =====================
  self.rightScroll = [[UIScrollView alloc] init];
  self.rightScroll.translatesAutoresizingMaskIntoConstraints = NO;
  self.rightScroll.showsVerticalScrollIndicator = NO;
  self.rightScroll.alwaysBounceVertical = YES;
  self.rightScroll.contentInset = UIEdgeInsetsMake(16.0, 0.0, 20.0, 0.0);
  [self.view addSubview:self.rightScroll];

  self.rowsStack = [[UIStackView alloc] init];
  self.rowsStack.axis = UILayoutConstraintAxisVertical;
  self.rowsStack.spacing = 9.0;
  self.rowsStack.translatesAutoresizingMaskIntoConstraints = NO;
  [self.rightScroll addSubview:self.rowsStack];

  [NSLayoutConstraint activateConstraints:@[
    [leftContainer.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:12.0],
    [leftContainer.topAnchor constraintEqualToAnchor:safe.topAnchor constant:8.0],
    [leftContainer.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor constant:-8.0],
    [leftContainer.widthAnchor constraintEqualToAnchor:safe.widthAnchor multiplier:0.36],

    [self.rightScroll.leadingAnchor constraintEqualToAnchor:leftContainer.trailingAnchor constant:14.0],
    [self.rightScroll.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-16.0],
    [self.rightScroll.topAnchor constraintEqualToAnchor:self.view.topAnchor],
    [self.rightScroll.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],

    [self.rowsStack.topAnchor constraintEqualToAnchor:self.rightScroll.contentLayoutGuide.topAnchor],
    [self.rowsStack.bottomAnchor constraintEqualToAnchor:self.rightScroll.contentLayoutGuide.bottomAnchor],
    [self.rowsStack.leadingAnchor constraintEqualToAnchor:self.rightScroll.contentLayoutGuide.leadingAnchor],
    [self.rowsStack.trailingAnchor constraintEqualToAnchor:self.rightScroll.contentLayoutGuide.trailingAnchor],
    [self.rowsStack.widthAnchor constraintEqualToAnchor:self.rightScroll.frameLayoutGuide.widthAnchor],
  ]];

  [self buildSettingsRows];
}

- (UILabel*)makeRightActionLabel {
  UILabel* lbl = [[UILabel alloc] init];
  lbl.font = [UIFont systemFontOfSize:14.5 weight:UIFontWeightMedium];
  lbl.textColor = [UIColor colorWithRed:1.0 green:0.93 blue:0.96 alpha:0.92];
  lbl.textAlignment = NSTextAlignmentRight;
  lbl.translatesAutoresizingMaskIntoConstraints = NO;
  return lbl;
}

- (void)pinAccessory:(UIView*)view intoRow:(MiaoGlassRow*)row width:(CGFloat)width height:(CGFloat)height {
  view.translatesAutoresizingMaskIntoConstraints = NO;
  [row.accessoryContainer addSubview:view];
  NSMutableArray* c = [NSMutableArray arrayWithArray:@[
    [view.topAnchor constraintEqualToAnchor:row.accessoryContainer.topAnchor],
    [view.bottomAnchor constraintEqualToAnchor:row.accessoryContainer.bottomAnchor],
    [view.leadingAnchor constraintEqualToAnchor:row.accessoryContainer.leadingAnchor],
    [view.trailingAnchor constraintEqualToAnchor:row.accessoryContainer.trailingAnchor],
  ]];
  if (width > 0) [c addObject:[view.widthAnchor constraintEqualToConstant:width]];
  if (height > 0) [c addObject:[view.heightAnchor constraintEqualToConstant:height]];
  [NSLayoutConstraint activateConstraints:c];
}

- (void)buildSettingsRows {
  NSUserDefaults* d = [NSUserDefaults standardUserDefaults];
  __weak MiaoLauncherViewController* weakSelf = self;

  // 1. Resolution (720p | 1080p) — like MK11 Docked | Handheld
  self.rowRes = [[MiaoGlassRow alloc] initWithSymbol:@"display" title:@"Resolution" hasInfo:NO];
  NSInteger resIdx = ([d integerForKey:kPrefResScale] >= 2) ? 1 : 0;
  self.segRes = [[MiaoPillSegment alloc] initWithTitles:@[@"720p", @"1080p"] selectedIndex:resIdx];
  self.segRes.onChange = ^(NSInteger idx) {
    [[NSUserDefaults standardUserDefaults] setInteger:(idx == 1 ? 2 : 1) forKey:kPrefResScale];
  };
  [self pinAccessory:self.segRes intoRow:self.rowRes width:158.0 height:32.0];
  [self.rowsStack addArrangedSubview:self.rowRes];

  // 2. Frame Rate (30 FPS | 60 FPS)
  self.rowFps = [[MiaoGlassRow alloc] initWithSymbol:@"gauge.with.dots.needle.67percent" title:@"Frame rate" hasInfo:NO];
  NSInteger fpsIdx = ([d integerForKey:kPrefFpsCap] <= 30) ? 0 : 1;
  self.segFps = [[MiaoPillSegment alloc] initWithTitles:@[@"30 FPS", @"60 FPS"] selectedIndex:fpsIdx];
  self.segFps.onChange = ^(NSInteger idx) {
    [[NSUserDefaults standardUserDefaults] setInteger:(idx == 0 ? 30 : 60) forKey:kPrefFpsCap];
  };
  [self pinAccessory:self.segFps intoRow:self.rowFps width:158.0 height:32.0];
  [self.rowsStack addArrangedSubview:self.rowFps];

  // 3. Language Dropdown (Tiếng Việt ⌄ / English ⌄) — exact MK11 menu style
  self.rowLang = [[MiaoGlassRow alloc] initWithSymbol:@"globe" title:@"Language" hasInfo:NO];
  self.langMenuButton = [UIButton buttonWithType:UIButtonTypeSystem];
  self.langMenuButton.showsMenuAsPrimaryAction = YES;
  self.langMenuButton.tintColor = [UIColor whiteColor];
  self.langMenuButton.titleLabel.font = [UIFont systemFontOfSize:14.5 weight:UIFontWeightMedium];
  [self rebuildLanguageMenu];
  [self pinAccessory:self.langMenuButton intoRow:self.rowLang width:0 height:32.0];
  [self.rowsStack addArrangedSubview:self.rowLang];

  // 4. Theme Backdrop (Sakura Pink | Deep Rose)
  self.rowTheme = [[MiaoGlassRow alloc] initWithSymbol:@"paintpalette" title:@"Sakura backdrop" hasInfo:NO];
  NSInteger themeIdx = [d integerForKey:kPrefThemePink];
  self.segTheme = [[MiaoPillSegment alloc] initWithTitles:@[@"Sakura", @"Night"] selectedIndex:themeIdx];
  self.segTheme.onChange = ^(NSInteger idx) {
    [[NSUserDefaults standardUserDefaults] setInteger:idx forKey:kPrefThemePink];
    [weakSelf applyThemeColors];
  };
  [self pinAccessory:self.segTheme intoRow:self.rowTheme width:158.0 height:32.0];
  [self.rowsStack addArrangedSubview:self.rowTheme];

  // 5. 6 GB RAM Optimizer (UISwitch)
  self.rowRam = [[MiaoGlassRow alloc] initWithSymbol:@"memorychip" title:@"6 GB RAM Optimizer" hasInfo:YES];
  self.ramSwitch = [[UISwitch alloc] init];
  self.ramSwitch.on = [d boolForKey:kPrefRam6GB];
  self.ramSwitch.onTintColor = MiaoColor(0xFF4D8D, 1.0);
  [self.ramSwitch addTarget:self action:@selector(ramSwitchChanged:) forControlEvents:UIControlEventValueChanged];
  [self pinAccessory:self.ramSwitch intoRow:self.rowRam width:0 height:0];
  self.rowRam.onInfoTapped = ^{
    [weakSelf showInfoTitle:[weakSelf T:@"Tối ưu RAM 6GB" en:@"6 GB RAM Optimizer"]
                    message:[weakSelf T:@"Giảm bộ nhớ đệm GPU & giải phóng tài nguyên nền giúp máy 6GB RAM tránh bị iOS đóng đột ngột (Jetsam)."
                                     en:@"Reduces GPU cache pressure and frees background buffers to prevent iOS Jetsam kills on 6 GB RAM devices."]];
  };
  [self.rowsStack addArrangedSubview:self.rowRam];

  // 6. V-Sync (UISwitch)
  self.rowVsync = [[MiaoGlassRow alloc] initWithSymbol:@"sparkles.tv" title:@"V-Sync" hasInfo:YES];
  self.vsyncSwitch = [[UISwitch alloc] init];
  self.vsyncSwitch.on = [d boolForKey:kPrefVsync];
  self.vsyncSwitch.onTintColor = MiaoColor(0xFF4D8D, 1.0);
  [self.vsyncSwitch addTarget:self action:@selector(vsyncSwitchChanged:) forControlEvents:UIControlEventValueChanged];
  [self pinAccessory:self.vsyncSwitch intoRow:self.rowVsync width:0 height:0];
  self.rowVsync.onInfoTapped = ^{
    [weakSelf showInfoTitle:@"V-Sync"
                    message:[weakSelf T:@"Đồng bộ khung hình với màn hình iPhone/iPad (MoltenVK) để hạn chế xé hình và giảm nóng máy."
                                     en:@"Synchronizes MoltenVK frame presentation with display refresh to eliminate tearing and reduce heat."]];
  };
  [self.rowsStack addArrangedSubview:self.rowVsync];

  // 7. Game Assets Folder (like MK11 Cloud saves -> Choose Folder...)
  self.rowAssets = [[MiaoGlassRow alloc] initWithSymbol:@"folder" title:@"Game assets" hasInfo:YES];
  self.assetsValueLabel = [self makeRightActionLabel];
  [self pinAccessory:self.assetsValueLabel intoRow:self.rowAssets width:0 height:0];
  self.rowAssets.onInfoTapped = ^{
    [weakSelf showInfoTitle:[weakSelf T:@"Thư mục assets/" en:@"Game assets/ Folder"]
                    message:[weakSelf T:@"Giải nén file ISO Xbox 360 của UFC Undisputed 3 (gồm default.xex và toàn bộ dữ liệu game) rồi chọn thư mục đó hoặc chép vào Tệp → Trên iPhone của tôi → UFC Undisputed 3 → assets."
                                     en:@"Extract your UFC Undisputed 3 Xbox 360 ISO (containing default.xex and game files) and pick that folder here, or copy into Files → On My iPhone → UFC Undisputed 3 → assets."]];
  };
  self.rowAssets.onRowTapped = ^{
    weakSelf.pickingModFolder = NO;
    [weakSelf openFolderPicker];
  };
  [self.rowsStack addArrangedSubview:self.rowAssets];

  // 8. Mod Packs
  self.rowMods = [[MiaoGlassRow alloc] initWithSymbol:@"shippingbox" title:@"Mod packs" hasInfo:YES];
  self.modsValueLabel = [self makeRightActionLabel];
  [self pinAccessory:self.modsValueLabel intoRow:self.rowMods width:0 height:0];
  self.rowMods.onInfoTapped = ^{
    [weakSelf showInfoTitle:[weakSelf T:@"Gói Mod (Mod Packs)" en:@"Mod Packs"]
                    message:[weakSelf T:@"Bật/tắt hoặc nhập thêm mod đặt trong thư mục Documents/mods/."
                                     en:@"Enable, disable, or import mod folders stored in Documents/mods/."]];
  };
  self.rowMods.onRowTapped = ^{
    [weakSelf openModsActionSheet];
  };
  [self.rowsStack addArrangedSubview:self.rowMods];

  // 9. Launch Log (miaoufc3.log)
  self.rowLog = [[MiaoGlassRow alloc] initWithSymbol:@"doc.text" title:@"Launch log" hasInfo:NO];
  self.logValueLabel = [self makeRightActionLabel];
  [self pinAccessory:self.logValueLabel intoRow:self.rowLog width:0 height:0];
  self.rowLog.onRowTapped = ^{
    [weakSelf openLogSheet];
  };
  [self.rowsStack addArrangedSubview:self.rowLog];

  // 10. Discord Credit
  self.rowDiscord = [[MiaoGlassRow alloc] initWithSymbol:@"bubble.left.and.bubble.right.fill" title:@"Discord" hasInfo:NO];
  self.discordValueLabel = [self makeRightActionLabel];
  self.discordValueLabel.text = @"Miaomiaocutene ›";
  [self pinAccessory:self.discordValueLabel intoRow:self.rowDiscord width:0 height:0];
  self.rowDiscord.onRowTapped = ^{
    NSURL* url = [NSURL URLWithString:kMiaoDiscordURL];
    if (url) [[UIApplication sharedApplication] openURL:url options:@{} completionHandler:nil];
  };
  [self.rowsStack addArrangedSubview:self.rowDiscord];
}

- (void)rebuildLanguageMenu {
  __weak MiaoLauncherViewController* weakSelf = self;
  UIAction* viAct = [UIAction actionWithTitle:@"Tiếng Việt"
                                        image:nil
                                   identifier:nil
                                      handler:^(__kindof UIAction* action) {
                                        (void)action;
                                        [[NSUserDefaults standardUserDefaults] setObject:@"vi" forKey:kPrefLang];
                                        [weakSelf rebuildLanguageMenu];
                                        [weakSelf refreshLocalizedTexts];
                                      }];
  viAct.state = [self isVI] ? UIMenuElementStateOn : UIMenuElementStateOff;

  UIAction* enAct = [UIAction actionWithTitle:@"English"
                                        image:nil
                                   identifier:nil
                                      handler:^(__kindof UIAction* action) {
                                        (void)action;
                                        [[NSUserDefaults standardUserDefaults] setObject:@"en" forKey:kPrefLang];
                                        [weakSelf rebuildLanguageMenu];
                                        [weakSelf refreshLocalizedTexts];
                                      }];
  enAct.state = ![self isVI] ? UIMenuElementStateOn : UIMenuElementStateOff;

  self.langMenuButton.menu = [UIMenu menuWithChildren:@[viAct, enAct]];
  NSString* label = [self isVI] ? @"Tiếng Việt ⌄" : @"English ⌄";
  [self.langMenuButton setTitle:label forState:UIControlStateNormal];
}

- (void)refreshLocalizedTexts {
  UIImageSymbolConfiguration* playCfg =
      [UIImageSymbolConfiguration configurationWithPointSize:15.0 weight:UIImageSymbolWeightBold];
  [self.playButton setImage:[UIImage systemImageNamed:@"play.fill" withConfiguration:playCfg]
                   forState:UIControlStateNormal];
  self.playButton.tintColor = [UIColor whiteColor];
  [self.playButton setTitle:[self T:@"  Chơi" en:@"  Play"] forState:UIControlStateNormal];

  self.rowRes.titleLabel.text     = [self T:@"Độ phân giải" en:@"Resolution"];
  self.rowFps.titleLabel.text     = [self T:@"Tốc độ khung hình" en:@"Frame rate"];
  self.rowLang.titleLabel.text    = [self T:@"Ngôn ngữ" en:@"Language"];
  self.rowTheme.titleLabel.text   = [self T:@"Nền Sakura" en:@"Sakura backdrop"];
  self.rowRam.titleLabel.text     = [self T:@"Tối ưu RAM 6GB" en:@"6 GB RAM Optimizer"];
  self.rowVsync.titleLabel.text   = @"V-Sync";
  self.rowAssets.titleLabel.text  = [self T:@"Dữ liệu game" en:@"Game assets"];
  self.rowMods.titleLabel.text    = [self T:@"Gói Mod" en:@"Mod packs"];
  self.rowLog.titleLabel.text     = [self T:@"Nhật ký khởi chạy" en:@"Launch log"];
  self.rowDiscord.titleLabel.text = @"Discord";

  BOOL ready = [self hasValidAssets];
  if (ready) {
    self.assetsValueLabel.text = [self T:@"Đã sẵn sàng ✓" en:@"Ready ✓"];
    self.assetsValueLabel.textColor = MiaoColor(0x98F5C4, 1.0);
    [self.statusBadge setTitle:[self T:@"● Đã có dữ liệu game" en:@"● Game Assets Ready"]
                      forState:UIControlStateNormal];
    [self.statusBadge setTitleColor:MiaoColor(0x98F5C4, 1.0) forState:UIControlStateNormal];
  } else {
    self.assetsValueLabel.text = [self T:@"Chọn thư mục..." en:@"Choose Folder..."];
    self.assetsValueLabel.textColor = [UIColor colorWithRed:1.0 green:0.93 blue:0.96 alpha:0.92];
    [self.statusBadge setTitle:[self T:@"⚠ Chưa có assets/ · Chạm để nhập" en:@"⚠ Missing assets/ · Tap to import"]
                      forState:UIControlStateNormal];
    [self.statusBadge setTitleColor:MiaoColor(0xFFD6E7, 1.0) forState:UIControlStateNormal];
  }

  NSInteger totalMods = (NSInteger)[self listModFolders].count;
  NSInteger activeMods = [self enabledModsCount];
  if (totalMods == 0) {
    self.modsValueLabel.text = [self T:@"Nhập Mod..." en:@"Import Mod..."];
  } else {
    self.modsValueLabel.text = [NSString stringWithFormat:[self T:@"%ld/%ld đang bật ›" en:@"%ld/%ld active ›"],
                                (long)activeMods, (long)totalMods];
  }

  self.logValueLabel.text = [self T:@"Xem miaoufc3.log ›" en:@"View miaoufc3.log ›"];
}

- (void)ramSwitchChanged:(UISwitch*)sender {
  [[NSUserDefaults standardUserDefaults] setBool:sender.isOn forKey:kPrefRam6GB];
}

- (void)vsyncSwitchChanged:(UISwitch*)sender {
  [[NSUserDefaults standardUserDefaults] setBool:sender.isOn forKey:kPrefVsync];
}

- (void)playDown {
  [UIView animateWithDuration:0.10 animations:^{
    self.playButton.transform = CGAffineTransformMakeScale(0.95, 0.95);
  }];
}

- (void)playUp {
  [UIView animateWithDuration:0.14 animations:^{
    self.playButton.transform = CGAffineTransformIdentity;
  }];
}

- (void)writeArgsFile {
  NSUserDefaults* d = [NSUserDefaults standardUserDefaults];
  NSInteger resScale = MAX(1, [d integerForKey:kPrefResScale]);
  NSInteger fpsCap   = ([d integerForKey:kPrefFpsCap] <= 30) ? 30 : 60;
  BOOL vsync         = [d boolForKey:kPrefVsync];
  BOOL ram6gb        = [d boolForKey:kPrefRam6GB];

  NSMutableArray<NSString*>* lines = [NSMutableArray array];
  [lines addObject:[NSString stringWithFormat:@"--resolution_scale=%ld", (long)resScale]];
  [lines addObject:[NSString stringWithFormat:@"--vsync=%@", vsync ? @"true" : @"false"]];
  [lines addObject:[NSString stringWithFormat:@"--target_fps=%ld", (long)fpsCap]];
  if (ram6gb) {
    [lines addObject:@"--miao_ram_opt=6gb"];
  }

  NSDictionary* map = [d dictionaryForKey:kPrefModsMap] ?: @{};
  for (NSString* mod in [self listModFolders]) {
    if ([map[mod] boolValue]) {
      [lines addObject:[NSString stringWithFormat:@"--miao_mod=%@", mod]];
    }
  }

  NSString* argsPath = [self.docsDir stringByAppendingPathComponent:@"args.txt"];
  NSString* content = [[lines componentsJoinedByString:@"\n"] stringByAppendingString:@"\n"];
  [content writeToFile:argsPath atomically:YES encoding:NSUTF8StringEncoding error:nil];
}

- (void)handlePlayTapped {
  [self playUp];
  if (![self hasValidAssets]) {
    UIAlertController* alert = [UIAlertController
        alertControllerWithTitle:[self T:@"Chưa có dữ liệu game (assets/)" en:@"Missing Game Assets (assets/)"]
                         message:[self T:@"Cần có file default.xex và toàn bộ dữ liệu giải nén từ ISO UFC Undisputed 3 trong thư mục assets/ để vào game. Cậu muốn chọn thư mục ngay không?"
                                      en:@"UFC Undisputed 3 requires extracted Xbox 360 ISO files (including default.xex) inside assets/. Would you like to select the folder now?"]
                  preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:[self T:@"Chọn thư mục assets" en:@"Choose Folder"]
                                              style:UIAlertActionStyleDefault
                                            handler:^(UIAlertAction* a) {
                                              (void)a;
                                              self.pickingModFolder = NO;
                                              [self openFolderPicker];
                                            }]];
    [alert addAction:[UIAlertAction actionWithTitle:[self T:@"Vẫn thử chạy" en:@"Launch Anyway"]
                                              style:UIAlertActionStyleDestructive
                                            handler:^(UIAlertAction* a) {
                                              (void)a;
                                              [self writeArgsFile];
                                              if (self.onPlayTapped) self.onPlayTapped();
                                            }]];
    [alert addAction:[UIAlertAction actionWithTitle:[self T:@"Huỷ" en:@"Cancel"]
                                              style:UIAlertActionStyleCancel
                                            handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
    return;
  }

  [self writeArgsFile];
  if (self.onPlayTapped) self.onPlayTapped();
}

- (void)handleStatusBadgeTap {
  if (![self hasValidAssets]) {
    self.pickingModFolder = NO;
    [self openFolderPicker];
  } else {
    [self openLogSheet];
  }
}

- (void)openFolderPicker {
  UIDocumentPickerViewController* picker =
      [[UIDocumentPickerViewController alloc] initForOpeningContentTypes:@[UTTypeFolder]];
  picker.delegate = self;
  picker.allowsMultipleSelection = NO;
  [self presentViewController:picker animated:YES completion:nil];
}

- (void)documentPicker:(UIDocumentPickerViewController*)controller
    didPickDocumentsAtURLs:(NSArray<NSURL*>*)urls {
  (void)controller;
  NSURL* srcURL = urls.firstObject;
  if (!srcURL) return;

  BOOL scoped = [srcURL startAccessingSecurityScopedResource];
  NSFileManager* fm = [NSFileManager defaultManager];

  if (self.pickingModFolder) {
    NSString* dst = [[self.docsDir stringByAppendingPathComponent:@"mods"]
        stringByAppendingPathComponent:srcURL.lastPathComponent];
    [fm removeItemAtPath:dst error:nil];
    NSError* err = nil;
    [fm copyItemAtPath:srcURL.path toPath:dst error:&err];
    if (!err) {
      NSMutableDictionary* map =
          [([[NSUserDefaults standardUserDefaults] dictionaryForKey:kPrefModsMap] ?: @{}) mutableCopy];
      map[srcURL.lastPathComponent] = @YES;
      [[NSUserDefaults standardUserDefaults] setObject:map forKey:kPrefModsMap];
    }
  } else {
    NSString* assetsDir = [self.docsDir stringByAppendingPathComponent:@"assets"];
    [fm createDirectoryAtPath:assetsDir withIntermediateDirectories:YES attributes:nil error:nil];
    NSArray<NSString*>* items = [fm contentsOfDirectoryAtPath:srcURL.path error:nil];
    for (NSString* item in items) {
      NSString* srcItem = [srcURL.path stringByAppendingPathComponent:item];
      NSString* dstItem = [assetsDir stringByAppendingPathComponent:item];
      [fm removeItemAtPath:dstItem error:nil];
      [fm copyItemAtPath:srcItem toPath:dstItem error:nil];
    }
  }

  if (scoped) [srcURL stopAccessingSecurityScopedResource];
  [self refreshLocalizedTexts];
}

- (void)openModsActionSheet {
  UIAlertController* sheet = [UIAlertController
      alertControllerWithTitle:[self T:@"Quản lý Mod Packs" en:@"Manage Mod Packs"]
                       message:[self T:@"Chạm vào mod để Bật/Tắt hoặc nhập thư mục mod mới."
                                    en:@"Tap a mod to toggle On/Off, or import a new mod folder."]
                preferredStyle:UIAlertControllerStyleActionSheet];

  NSDictionary* map = [[NSUserDefaults standardUserDefaults] dictionaryForKey:kPrefModsMap] ?: @{};
  for (NSString* mod in [self listModFolders]) {
    BOOL on = [map[mod] boolValue];
    NSString* label = [NSString stringWithFormat:@"%@  %@", on ? @"✅" : @"⬜️", mod];
    [sheet addAction:[UIAlertAction actionWithTitle:label
                                              style:UIAlertActionStyleDefault
                                            handler:^(UIAlertAction* a) {
                                              (void)a;
                                              NSMutableDictionary* m =
                                                  [([[NSUserDefaults standardUserDefaults]
                                                      dictionaryForKey:kPrefModsMap] ?: @{}) mutableCopy];
                                              m[mod] = @(!on);
                                              [[NSUserDefaults standardUserDefaults] setObject:m forKey:kPrefModsMap];
                                              [self refreshLocalizedTexts];
                                            }]];
  }

  [sheet addAction:[UIAlertAction actionWithTitle:[self T:@"+ Nhập thư mục Mod" en:@"+ Import Mod Folder"]
                                            style:UIAlertActionStyleDefault
                                          handler:^(UIAlertAction* a) {
                                            (void)a;
                                            self.pickingModFolder = YES;
                                            [self openFolderPicker];
                                          }]];
  [sheet addAction:[UIAlertAction actionWithTitle:[self T:@"Đóng" en:@"Close"]
                                            style:UIAlertActionStyleCancel
                                          handler:nil]];

  sheet.popoverPresentationController.sourceView = self.rowMods;
  sheet.popoverPresentationController.sourceRect = self.rowMods.bounds;
  [self presentViewController:sheet animated:YES completion:nil];
}

- (void)openLogSheet {
  MiaoLogSheetVC* vc = [[MiaoLogSheetVC alloc] init];
  vc.logPath = [self.docsDir stringByAppendingPathComponent:@"miaoufc3.log"];
  vc.isVI = [self isVI];
  vc.modalPresentationStyle = UIModalPresentationPageSheet;
  [self presentViewController:vc animated:YES completion:nil];
}

- (void)showInfoTitle:(NSString*)title message:(NSString*)msg {
  UIAlertController* alert = [UIAlertController alertControllerWithTitle:title
                                                                 message:msg
                                                          preferredStyle:UIAlertControllerStyleAlert];
  [alert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
  [self presentViewController:alert animated:YES completion:nil];
}

@end

// ============================================================================
// C Entry Point for Launcher Modal Runloop
// ============================================================================
extern "C" void MiaoLauncherShowAndWait(const char* docs_dir_utf8, const char* last_error_utf8) {
  @autoreleasepool {
    NSString* docsDir = docs_dir_utf8 ? [NSString stringWithUTF8String:docs_dir_utf8] : NSTemporaryDirectory();
    NSString* lastErr = (last_error_utf8 && last_error_utf8[0]) ? [NSString stringWithUTF8String:last_error_utf8] : nil;

    UIWindowScene* activeScene = nil;
    for (UIScene* scene in [UIApplication sharedApplication].connectedScenes) {
      if ([scene isKindOfClass:[UIWindowScene class]]) {
        activeScene = (UIWindowScene*)scene;
        if (scene.activationState == UISceneActivationStateForegroundActive) break;
      }
    }

    UIWindow* window = nil;
    if (activeScene) {
      window = [[UIWindow alloc] initWithWindowScene:activeScene];
    } else {
      window = [[UIWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];
    }
    window.windowLevel = UIWindowLevelNormal + 1.0;

    __block BOOL done = NO;
    MiaoLauncherViewController* vc = [[MiaoLauncherViewController alloc] init];
    vc.docsDir = docsDir;
    vc.lastError = lastErr;
    vc.onPlayTapped = ^{
      done = YES;
    };

    window.rootViewController = vc;
    [window makeKeyAndVisible];

    while (!done) {
      @autoreleasepool {
        [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
                                 beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.02]];
      }
    }

    window.hidden = YES;
    window.rootViewController = nil;
    window = nil;
  }
}

// ============================================================================
// Dedicated UIApplicationDelegate + UIWindowSceneDelegate (iOS 17-27 compliant)
// IMPORTANT: Never run g_miao_main_fn inside dispatch_async(dispatch_get_main_queue())
// because spinning a modal runloop inside a GCD main-queue block deadlocks UIKit's
// internal main-queue dispatches (UIMenu, UIAlertController, UIDocumentPicker).
// Using performSelector:afterDelay: schedules on NSRunLoop while keeping GCD main queue FREE!
// ============================================================================
static int g_miao_argc = 0;
static char** g_miao_argv = nullptr;
static int (*g_miao_main_fn)(int, char**) = nullptr;
static BOOL g_miao_main_started = NO;

@interface MiaoSceneDelegate : UIResponder <UIWindowSceneDelegate>
@property (nonatomic, strong) UIWindow* window;
@end

@implementation MiaoSceneDelegate

- (void)miaoStartMainOnRunLoop {
  if (g_miao_main_started) return;
  g_miao_main_started = YES;
  if (g_miao_main_fn) {
    int rc = g_miao_main_fn(g_miao_argc, g_miao_argv);
    (void)rc;
  }
}

- (void)scene:(UIScene*)scene
    willConnectToSession:(UISceneSession*)session
                 options:(UISceneConnectionOptions*)connectionOptions {
  (void)session;
  (void)connectionOptions;
  if (![scene isKindOfClass:[UIWindowScene class]]) return;
  UIWindowScene* windowScene = (UIWindowScene*)scene;
  self.window = [[UIWindow alloc] initWithWindowScene:windowScene];
  UIViewController* splash = [[UIViewController alloc] init];
  splash.view.backgroundColor = MiaoColor(0x280D1F, 1.0);
  self.window.rootViewController = splash;
  [self.window makeKeyAndVisible];
  [self performSelector:@selector(miaoStartMainOnRunLoop) withObject:nil afterDelay:0.05];
}

@end

@interface MiaoAppDelegate : UIResponder <UIApplicationDelegate>
@property (nonatomic, strong) UIWindow* window;
@end

@implementation MiaoAppDelegate

- (BOOL)application:(UIApplication*)application didFinishLaunchingWithOptions:(NSDictionary*)launchOptions {
  (void)application;
  (void)launchOptions;
  return YES;
}

- (UIInterfaceOrientationMask)application:(UIApplication*)application
    supportedInterfaceOrientationsForWindow:(UIWindow*)window {
  (void)application;
  (void)window;
  return UIInterfaceOrientationMaskLandscape;
}

- (UISceneConfiguration*)application:(UIApplication*)application
    configurationForConnectingSceneSession:(UISceneSession*)connectingSceneSession
                                   options:(UISceneConnectionOptions*)options {
  (void)application;
  (void)options;
  UISceneConfiguration* cfg = [[UISceneConfiguration alloc] initWithName:@"Default Configuration"
                                                            sessionRole:connectingSceneSession.role];
  cfg.delegateClass = [MiaoSceneDelegate class];
  return cfg;
}

@end

extern "C" int MiaoRunApp(int argc, char* argv[], int (*main_fn)(int, char**)) {
  @autoreleasepool {
    NSArray<NSString*>* dirs = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES);
    if (dirs.count > 0) {
      NSString* logPath = [dirs.firstObject stringByAppendingPathComponent:@"miaoufc3.log"];
      FILE* f = fopen(logPath.UTF8String, "a");
      if (f) {
        fprintf(f, "\n[MiaoBoot] MiaoRunApp entered -> launching MiaoAppDelegate/MiaoSceneDelegate (Port by Miaomiaocutene)\n");
        fflush(f);
        fclose(f);
      }
    }

    g_miao_argc = argc;
    g_miao_argv = argv;
    g_miao_main_fn = main_fn;
    return UIApplicationMain(argc, argv, nil, NSStringFromClass([MiaoAppDelegate class]));
  }
}
