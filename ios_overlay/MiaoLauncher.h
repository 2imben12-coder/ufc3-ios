#pragma once

#ifdef __cplusplus
extern "C" {
#endif

// Starts UIKit with a unique MiaoAppDelegate (avoiding SDLUIKitDelegate class collision
// between statically linked SDL3 in ufc3 and rexruntime.framework) and invokes main_fn.
int MiaoRunApp(int argc, char* argv[], int (*main_fn)(int, char**));

// Displays the native UIKit Miao iOS Launcher (iPhone & iPad responsive, EN/VI,
// Sakura Pastel / Dark theme, Graphics & 6GB RAM settings, Mod Pack, miaoufc3.log viewer)
// and pumps the UIKit runloop until the user taps PLAY.
// Writes all active launch arguments to <docs_dir_utf8>/args.txt.
void MiaoLauncherShowAndWait(const char* docs_dir_utf8, const char* last_error_utf8);

#ifdef __cplusplus
}
#endif
