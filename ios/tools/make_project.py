#!/usr/bin/env python3
"""Writes ios/MilesGrantGolf.xcodeproj/project.pbxproj (iPhone app with its Live Activity widget extension +
embedded Watch app with its complication widget extension + local MGGKit package).

Source folders are Xcode "synchronized" folders, so adding a .swift file to MilesGrantGolf/ or
MilesGrantGolfWatch/ needs no project edit. Re-run this only to change targets or build settings.
Set DEVELOPMENT_TEAM below (or in Xcode's Signing tab) to build for a real device.
"""
import os

DEVELOPMENT_TEAM = os.environ.get("MGG_TEAM_ID", "")
BUNDLE_ID = "golf.milesgrant.app"
VERSION, BUILD = "0.7.4", "1"

ids = iter(f"{0xA1B2C3D40000000000000000 + i:024X}" for i in range(1, 200))
N = lambda: next(ids)

PROJ, MAIN, PRODUCTS = N(), N(), N()
IOS_GRP, WATCH_GRP = N(), N()
IOS_PRODUCT, WATCH_PRODUCT = N(), N()
PKG_REF, IOS_PKG_DEP, WATCH_PKG_DEP = N(), N(), N()
IOS_PKG_BF, WATCH_PKG_BF, EMBED_BF = N(), N(), N()
IOS_T, WATCH_T = N(), N()
IOS_SRC, IOS_FW, IOS_RES, IOS_EMBED = N(), N(), N(), N()
W_SRC, W_FW, W_RES = N(), N(), N()
PROXY, DEP = N(), N()
P_DBG, P_REL, P_LIST = N(), N(), N()
I_DBG, I_REL, I_LIST = N(), N(), N()
W_DBG, W_REL, W_LIST = N(), N(), N()
# Watch complication (WidgetKit extension embedded in the Watch app). New IDs go last so older ones stay put.
WID_GRP, WID_PRODUCT, WID_PKG_DEP, WID_PKG_BF, WID_EMBED_BF = N(), N(), N(), N(), N()
WID_T, WID_SRC, WID_FW, WID_RES, W_EMBED = N(), N(), N(), N(), N()
WID_PROXY, WID_DEP = N(), N()
WID_DBG, WID_REL, WID_LIST = N(), N(), N()
# iPhone widget extension (Live Activity on the Lock Screen), embedded in the iPhone app. Own ID range so it
# never collides with IDs other targets append above.
lids = iter(f"{0xA1B2C3D4000000000000F000 + i:024X}" for i in range(1, 100))
L = lambda: next(lids)
LA_GRP, LA_PRODUCT, LA_PKG_DEP, LA_PKG_BF, LA_EMBED_BF = L(), L(), L(), L(), L()
LA_T, LA_SRC, LA_FW, LA_RES, IOS_EXT_EMBED = L(), L(), L(), L(), L()
LA_PROXY, LA_DEP = L(), L()
LA_DBG, LA_REL, LA_LIST = L(), L(), L()


def settings(d, indent="\t\t\t\t"):
    out = []
    for k in sorted(d):
        v = d[k]
        if isinstance(v, list):
            items = "".join(f'{indent}\t"{x}",\n' for x in v)
            out.append(f"{indent}{k} = (\n{items}{indent});")
        else:
            s = str(v)
            if not s or any(c in s for c in ' $()-+,/:;=@"<>\'') and not (s.startswith('"')):
                s = '"' + s.replace('"', '\\"') + '"'
            out.append(f"{indent}{k} = {s};")
    return "\n".join(out)


common_proj = {
    "ALWAYS_SEARCH_USER_PATHS": "NO",
    "CLANG_ENABLE_MODULES": "YES",
    "ENABLE_STRICT_OBJC_MSGSEND": "YES",
    "ENABLE_USER_SCRIPT_SANDBOXING": "YES",
    "GCC_NO_COMMON_BLOCKS": "YES",
    "IPHONEOS_DEPLOYMENT_TARGET": "18.0",
    "WATCHOS_DEPLOYMENT_TARGET": "11.0",
    "LOCALIZATION_PREFERS_STRING_CATALOGS": "YES",
    "SWIFT_VERSION": "6.0",
    "MTL_FAST_MATH": "YES",
}
proj_dbg = {**common_proj, "DEBUG_INFORMATION_FORMAT": "dwarf", "ENABLE_TESTABILITY": "YES", "GCC_OPTIMIZATION_LEVEL": "0",
            "ONLY_ACTIVE_ARCH": "YES", "SWIFT_ACTIVE_COMPILATION_CONDITIONS": "DEBUG $(inherited)", "SWIFT_OPTIMIZATION_LEVEL": "-Onone",
            "MTL_ENABLE_DEBUG_INFO": "INCLUDE_SOURCE"}
proj_rel = {**common_proj, "DEBUG_INFORMATION_FORMAT": "dwarf-with-dsym", "ENABLE_NS_ASSERTIONS": "NO", "SWIFT_COMPILATION_MODE": "wholemodule",
            "VALIDATE_PRODUCT": "YES", "MTL_ENABLE_DEBUG_INFO": "NO"}

location_text = "Shows your distance to the green and the hazards on each hole."
watch_location_text = "Miles Grant uses your watch's location during your round to show how far you are from the pin, mark where each shot was, and draw you on the hole maps. Your location stays on your watch and phone."
ios = {
    "ASSETCATALOG_COMPILER_APPICON_NAME": "AppIcon",
    "ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME": "AccentColor",
    # Push Notifications (lightning alerts from the Worker, docs/apns.md). "development" here; the App Store /
    # TestFlight export switches it to "production" from the distribution profile. App Group
    # "group.golf.milesgrant.app" shares the round with the Home / Lock Screen widgets.
    "CODE_SIGN_ENTITLEMENTS": "Config/iOS.entitlements",
    "CODE_SIGN_STYLE": "Automatic",
    "CURRENT_PROJECT_VERSION": BUILD,
    "DEVELOPMENT_TEAM": DEVELOPMENT_TEAM,
    "ENABLE_PREVIEWS": "YES",
    "GENERATE_INFOPLIST_FILE": "YES",
    "INFOPLIST_FILE": "Config/iOS-Info.plist",  # branded launch screen (white + ball logo)
    "INFOPLIST_KEY_CFBundleDisplayName": "Miles Grant",
    "INFOPLIST_KEY_LSApplicationCategoryType": "public.app-category.sports",
    "INFOPLIST_KEY_NSLocationWhenInUseUsageDescription": location_text,
    "INFOPLIST_KEY_NSSupportsLiveActivities": "YES",  # round in progress on the Lock Screen
    # MGGKit links CoreMotion, so Apple requires this even though the iPhone no longer moves the 3D view by tilt
    # (ITMS-90683 on build 202612132300). Config/iOS-Info.plist carries the same text.
    "INFOPLIST_KEY_NSMotionUsageDescription": "MG GOLF uses your phone's motion sensors only to support swing and shot features during a round. Nothing is recorded or sent anywhere.",
    "INFOPLIST_KEY_UIApplicationSceneManifest_Generation": "YES",
    "INFOPLIST_KEY_UIApplicationSupportsIndirectInputEvents": "YES",
    "INFOPLIST_KEY_UISupportedInterfaceOrientations": "UIInterfaceOrientationPortrait",
    "LD_RUNPATH_SEARCH_PATHS": ["$(inherited)", "@executable_path/Frameworks"],
    "MARKETING_VERSION": VERSION,
    "PRODUCT_BUNDLE_IDENTIFIER": BUNDLE_ID,
    "PRODUCT_NAME": "$(TARGET_NAME)",
    "SDKROOT": "iphoneos",
    "SUPPORTED_PLATFORMS": "iphoneos iphonesimulator",
    "SUPPORTS_MACCATALYST": "NO",
    "SWIFT_EMIT_LOC_STRINGS": "YES",
    "TARGETED_DEVICE_FAMILY": "1",
}
watch = {
    "ASSETCATALOG_COMPILER_APPICON_NAME": "AppIcon",
    "ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME": "AccentColor",
    "CODE_SIGN_ENTITLEMENTS": "Config/Watch.entitlements",
    "CODE_SIGN_STYLE": "Automatic",
    "CURRENT_PROJECT_VERSION": BUILD,
    "DEVELOPMENT_TEAM": DEVELOPMENT_TEAM,
    "ENABLE_PREVIEWS": "YES",
    "GENERATE_INFOPLIST_FILE": "YES",
    "INFOPLIST_KEY_CFBundleDisplayName": "Miles Grant",
    # Same plain words as the Watch's explainer screens (MGGKit PermissionExplainers.swift) and the privacy policy.
    "INFOPLIST_KEY_NSLocationWhenInUseUsageDescription": watch_location_text,
    "INFOPLIST_KEY_NSMicrophoneUsageDescription": "Miles Grant can listen for the click of your club hitting the ball, to tell a real shot from a practice swing and rate how clean the strike sounded. The microphone turns on only for a moment while you swing. The sound stays on your watch, is never recorded, saved or sent anywhere, and is not used to listen to conversations.",
    "INFOPLIST_KEY_NSMotionUsageDescription": "Miles Grant can notice when you swing and mark where your ball was, so you don't have to tap. It uses your watch's motion sensors during your round.",
    # A round runs as a golf workout (HealthKit entitlement in Config/Watch.entitlements; WKBackgroundModes
    # workout-processing in Config/Watch-Info.plist) so GPS and swing counting keep going with the wrist down.
    "INFOPLIST_FILE": "Config/Watch-Info.plist",
    "INFOPLIST_KEY_NSHealthShareUsageDescription": "Miles Grant shows your heart rate, calories and steps during your round.",
    "INFOPLIST_KEY_NSHealthUpdateUsageDescription": "Miles Grant runs your round as a golf workout, so yardages and shot marking keep working when you lower your wrist. Heart rate, calories and steps go to the Health app.",
    "INFOPLIST_KEY_UISupportedInterfaceOrientations": "UIInterfaceOrientationPortrait UIInterfaceOrientationPortraitUpsideDown",
    "INFOPLIST_KEY_WKCompanionAppBundleIdentifier": BUNDLE_ID,
    "INFOPLIST_KEY_WKRunsIndependentlyOfCompanionApp": "NO",
    "LD_RUNPATH_SEARCH_PATHS": ["$(inherited)", "@executable_path/Frameworks"],
    "MARKETING_VERSION": VERSION,
    "PRODUCT_BUNDLE_IDENTIFIER": BUNDLE_ID + ".watchkitapp",
    "PRODUCT_NAME": "$(TARGET_NAME)",
    "SDKROOT": "watchos",
    "SKIP_INSTALL": "YES",
    "SWIFT_EMIT_LOC_STRINGS": "YES",
    "TARGETED_DEVICE_FAMILY": "4",
}

# App Group "group.golf.milesgrant.app" (Config/*.entitlements) lets the Watch app hand the yardage to the complication
# (and, on the iPhone, the app hand the round to its widgets).
widget = {
    "CODE_SIGN_ENTITLEMENTS": "Config/WatchWidgets.entitlements",
    "CODE_SIGN_STYLE": "Automatic",
    "CURRENT_PROJECT_VERSION": BUILD,
    "DEVELOPMENT_TEAM": DEVELOPMENT_TEAM,
    "ENABLE_PREVIEWS": "YES",
    "GENERATE_INFOPLIST_FILE": "YES",
    "INFOPLIST_FILE": "Config/WatchWidgets-Info.plist",
    "INFOPLIST_KEY_CFBundleDisplayName": "Miles Grant",
    "LD_RUNPATH_SEARCH_PATHS": ["$(inherited)", "@executable_path/Frameworks", "@executable_path/../../Frameworks"],
    "MARKETING_VERSION": VERSION,
    "PRODUCT_BUNDLE_IDENTIFIER": BUNDLE_ID + ".watchkitapp.widgets",
    "PRODUCT_NAME": "$(TARGET_NAME)",
    "SDKROOT": "watchos",
    "SKIP_INSTALL": "YES",
    "SWIFT_EMIT_LOC_STRINGS": "YES",
    "TARGETED_DEVICE_FAMILY": "4",
}

# iPhone widget extension: Live Activity (hole, yardage, score, lightning) on the Lock Screen and Watch Smart Stack,
# plus the Home Screen / Lock Screen widgets (course conditions, your round). The App Group lets the iPhone app hand
# the round in progress, last round and account id to the widgets (no session token is shared).
live_activity = {
    "CODE_SIGN_ENTITLEMENTS": "Config/iOSWidgets.entitlements",
    "CODE_SIGN_STYLE": "Automatic",
    "CURRENT_PROJECT_VERSION": BUILD,
    "DEVELOPMENT_TEAM": DEVELOPMENT_TEAM,
    "ENABLE_PREVIEWS": "YES",
    "GENERATE_INFOPLIST_FILE": "YES",
    "INFOPLIST_FILE": "Config/iOSWidgets-Info.plist",
    "INFOPLIST_KEY_CFBundleDisplayName": "Miles Grant",
    "LD_RUNPATH_SEARCH_PATHS": ["$(inherited)", "@executable_path/Frameworks", "@executable_path/../../Frameworks"],
    "MARKETING_VERSION": VERSION,
    "PRODUCT_BUNDLE_IDENTIFIER": BUNDLE_ID + ".widgets",
    "PRODUCT_NAME": "$(TARGET_NAME)",
    "SDKROOT": "iphoneos",
    "SKIP_INSTALL": "YES",
    "SUPPORTED_PLATFORMS": "iphoneos iphonesimulator",
    "SUPPORTS_MACCATALYST": "NO",
    "SWIFT_EMIT_LOC_STRINGS": "YES",
    "TARGETED_DEVICE_FAMILY": "1",
}


def cfg(i, name, s):
    return f"\t\t{i} /* {name} */ = {{\n\t\t\tisa = XCBuildConfiguration;\n\t\t\tbuildSettings = {{\n{settings(s)}\n\t\t\t}};\n\t\t\tname = {name};\n\t\t}};\n"


def cfglist(i, what, d, r):
    return (f"\t\t{i} /* Build configuration list for {what} */ = {{\n\t\t\tisa = XCConfigurationList;\n\t\t\tbuildConfigurations = (\n"
            f"\t\t\t\t{d} /* Debug */,\n\t\t\t\t{r} /* Release */,\n\t\t\t);\n\t\t\tdefaultConfigurationIsVisible = 0;\n"
            f"\t\t\tdefaultConfigurationName = Release;\n\t\t}};\n")


def phase(i, isa, name, files=(), extra=""):
    fl = "".join(f"\t\t\t\t{f},\n" for f in files)
    return (f"\t\t{i} /* {name} */ = {{\n\t\t\tisa = {isa};\n\t\t\tbuildActionMask = 2147483647;\n{extra}\t\t\tfiles = (\n{fl}\t\t\t);\n"
            f"\t\t\trunOnlyForDeploymentPostprocessing = 0;\n\t\t}};\n")


def target(i, name, lst, phases, group, pkgdep, product, ptype, deps=()):
    ph = "".join(f"\t\t\t\t{p},\n" for p in phases)
    dp = "".join(f"\t\t\t\t{d},\n" for d in deps)
    return (f"\t\t{i} /* {name} */ = {{\n\t\t\tisa = PBXNativeTarget;\n\t\t\tbuildConfigurationList = {lst};\n\t\t\tbuildPhases = (\n{ph}\t\t\t);\n"
            f"\t\t\tbuildRules = (\n\t\t\t);\n\t\t\tdependencies = (\n{dp}\t\t\t);\n\t\t\tfileSystemSynchronizedGroups = (\n\t\t\t\t{group},\n\t\t\t);\n"
            f"\t\t\tname = {name};\n\t\t\tpackageProductDependencies = (\n\t\t\t\t{pkgdep},\n\t\t\t);\n\t\t\tproductName = {name};\n"
            f"\t\t\tproductReference = {product};\n\t\t\tproductType = \"{ptype}\";\n\t\t}};\n")


o = []
o.append("// !$*UTF8*$!\n{\n\tarchiveVersion = 1;\n\tclasses = {\n\t};\n\tobjectVersion = 77;\n\tobjects = {\n\n")
o.append("/* Begin PBXBuildFile section */\n")
o.append(f"\t\t{IOS_PKG_BF} /* MGGKit */ = {{isa = PBXBuildFile; productRef = {IOS_PKG_DEP}; }};\n")
o.append(f"\t\t{WATCH_PKG_BF} /* MGGKit */ = {{isa = PBXBuildFile; productRef = {WATCH_PKG_DEP}; }};\n")
o.append(f"\t\t{WID_PKG_BF} /* MGGKit */ = {{isa = PBXBuildFile; productRef = {WID_PKG_DEP}; }};\n")
o.append(f"\t\t{WID_EMBED_BF} /* MilesGrantGolfWatchWidgets.appex in Embed Foundation Extensions */ = {{isa = PBXBuildFile; fileRef = {WID_PRODUCT}; settings = {{ATTRIBUTES = (RemoveHeadersOnCopy, ); }}; }};\n")
o.append(f"\t\t{LA_PKG_BF} /* MGGKit */ = {{isa = PBXBuildFile; productRef = {LA_PKG_DEP}; }};\n")
o.append(f"\t\t{LA_EMBED_BF} /* MilesGrantGolfWidgets.appex in Embed Foundation Extensions */ = {{isa = PBXBuildFile; fileRef = {LA_PRODUCT}; settings = {{ATTRIBUTES = (RemoveHeadersOnCopy, ); }}; }};\n")
o.append(f"\t\t{EMBED_BF} /* MilesGrantGolfWatch.app in Embed Watch Content */ = {{isa = PBXBuildFile; fileRef = {WATCH_PRODUCT}; settings = {{ATTRIBUTES = (RemoveHeadersOnCopy, ); }}; }};\n")
o.append("/* End PBXBuildFile section */\n\n")
o.append("/* Begin PBXContainerItemProxy section */\n")
o.append(f"\t\t{PROXY} = {{\n\t\t\tisa = PBXContainerItemProxy;\n\t\t\tcontainerPortal = {PROJ};\n\t\t\tproxyType = 1;\n\t\t\tremoteGlobalIDString = {WATCH_T};\n\t\t\tremoteInfo = MilesGrantGolfWatch;\n\t\t}};\n")
o.append(f"\t\t{WID_PROXY} = {{\n\t\t\tisa = PBXContainerItemProxy;\n\t\t\tcontainerPortal = {PROJ};\n\t\t\tproxyType = 1;\n\t\t\tremoteGlobalIDString = {WID_T};\n\t\t\tremoteInfo = MilesGrantGolfWatchWidgets;\n\t\t}};\n")
o.append(f"\t\t{LA_PROXY} = {{\n\t\t\tisa = PBXContainerItemProxy;\n\t\t\tcontainerPortal = {PROJ};\n\t\t\tproxyType = 1;\n\t\t\tremoteGlobalIDString = {LA_T};\n\t\t\tremoteInfo = MilesGrantGolfWidgets;\n\t\t}};\n")
o.append("/* End PBXContainerItemProxy section */\n\n")
o.append("/* Begin PBXCopyFilesBuildPhase section */\n")
o.append(phase(IOS_EMBED, "PBXCopyFilesBuildPhase", "Embed Watch Content", [EMBED_BF],
               '\t\t\tdstPath = "$(CONTENTS_FOLDER_PATH)/Watch";\n\t\t\tdstSubfolderSpec = 16;\n\t\t\tname = "Embed Watch Content";\n'))
o.append(phase(W_EMBED, "PBXCopyFilesBuildPhase", "Embed Foundation Extensions", [WID_EMBED_BF],
               '\t\t\tdstPath = "";\n\t\t\tdstSubfolderSpec = 13;\n\t\t\tname = "Embed Foundation Extensions";\n'))
o.append(phase(IOS_EXT_EMBED, "PBXCopyFilesBuildPhase", "Embed Foundation Extensions", [LA_EMBED_BF],
               '\t\t\tdstPath = "";\n\t\t\tdstSubfolderSpec = 13;\n\t\t\tname = "Embed Foundation Extensions";\n'))
o.append("/* End PBXCopyFilesBuildPhase section */\n\n")
o.append("/* Begin PBXFileReference section */\n")
o.append(f"\t\t{IOS_PRODUCT} /* MilesGrantGolf.app */ = {{isa = PBXFileReference; explicitFileType = wrapper.application; includeInIndex = 0; path = MilesGrantGolf.app; sourceTree = BUILT_PRODUCTS_DIR; }};\n")
o.append(f"\t\t{WATCH_PRODUCT} /* MilesGrantGolfWatch.app */ = {{isa = PBXFileReference; explicitFileType = wrapper.application; includeInIndex = 0; path = MilesGrantGolfWatch.app; sourceTree = BUILT_PRODUCTS_DIR; }};\n")
o.append(f"\t\t{WID_PRODUCT} /* MilesGrantGolfWatchWidgets.appex */ = {{isa = PBXFileReference; explicitFileType = \"wrapper.app-extension\"; includeInIndex = 0; path = MilesGrantGolfWatchWidgets.appex; sourceTree = BUILT_PRODUCTS_DIR; }};\n")
o.append(f"\t\t{LA_PRODUCT} /* MilesGrantGolfWidgets.appex */ = {{isa = PBXFileReference; explicitFileType = \"wrapper.app-extension\"; includeInIndex = 0; path = MilesGrantGolfWidgets.appex; sourceTree = BUILT_PRODUCTS_DIR; }};\n")
o.append("/* End PBXFileReference section */\n\n")
o.append("/* Begin PBXFileSystemSynchronizedRootGroup section */\n")
o.append(f"\t\t{IOS_GRP} /* MilesGrantGolf */ = {{\n\t\t\tisa = PBXFileSystemSynchronizedRootGroup;\n\t\t\tpath = MilesGrantGolf;\n\t\t\tsourceTree = \"<group>\";\n\t\t}};\n")
o.append(f"\t\t{WATCH_GRP} /* MilesGrantGolfWatch */ = {{\n\t\t\tisa = PBXFileSystemSynchronizedRootGroup;\n\t\t\tpath = MilesGrantGolfWatch;\n\t\t\tsourceTree = \"<group>\";\n\t\t}};\n")
o.append(f"\t\t{WID_GRP} /* MilesGrantGolfWatchWidgets */ = {{\n\t\t\tisa = PBXFileSystemSynchronizedRootGroup;\n\t\t\tpath = MilesGrantGolfWatchWidgets;\n\t\t\tsourceTree = \"<group>\";\n\t\t}};\n")
o.append(f"\t\t{LA_GRP} /* MilesGrantGolfWidgets */ = {{\n\t\t\tisa = PBXFileSystemSynchronizedRootGroup;\n\t\t\tpath = MilesGrantGolfWidgets;\n\t\t\tsourceTree = \"<group>\";\n\t\t}};\n")
o.append("/* End PBXFileSystemSynchronizedRootGroup section */\n\n")
o.append("/* Begin PBXFrameworksBuildPhase section */\n")
o.append(phase(IOS_FW, "PBXFrameworksBuildPhase", "Frameworks", [IOS_PKG_BF]))
o.append(phase(W_FW, "PBXFrameworksBuildPhase", "Frameworks", [WATCH_PKG_BF]))
o.append(phase(WID_FW, "PBXFrameworksBuildPhase", "Frameworks", [WID_PKG_BF]))
o.append(phase(LA_FW, "PBXFrameworksBuildPhase", "Frameworks", [LA_PKG_BF]))
o.append("/* End PBXFrameworksBuildPhase section */\n\n")
o.append("/* Begin PBXGroup section */\n")
o.append(f"\t\t{MAIN} = {{\n\t\t\tisa = PBXGroup;\n\t\t\tchildren = (\n\t\t\t\t{IOS_GRP},\n\t\t\t\t{WATCH_GRP},\n\t\t\t\t{WID_GRP},\n\t\t\t\t{LA_GRP},\n\t\t\t\t{PRODUCTS},\n\t\t\t);\n\t\t\tsourceTree = \"<group>\";\n\t\t}};\n")
o.append(f"\t\t{PRODUCTS} /* Products */ = {{\n\t\t\tisa = PBXGroup;\n\t\t\tchildren = (\n\t\t\t\t{IOS_PRODUCT},\n\t\t\t\t{WATCH_PRODUCT},\n\t\t\t\t{WID_PRODUCT},\n\t\t\t\t{LA_PRODUCT},\n\t\t\t);\n\t\t\tname = Products;\n\t\t\tsourceTree = \"<group>\";\n\t\t}};\n")
o.append("/* End PBXGroup section */\n\n")
o.append("/* Begin PBXNativeTarget section */\n")
o.append(target(IOS_T, "MilesGrantGolf", I_LIST, [IOS_SRC, IOS_FW, IOS_RES, IOS_EMBED, IOS_EXT_EMBED], IOS_GRP, IOS_PKG_DEP,
                IOS_PRODUCT, "com.apple.product-type.application", [DEP, LA_DEP]))
o.append(target(WATCH_T, "MilesGrantGolfWatch", W_LIST, [W_SRC, W_FW, W_RES, W_EMBED], WATCH_GRP, WATCH_PKG_DEP, WATCH_PRODUCT,
                "com.apple.product-type.application", [WID_DEP]))
o.append(target(WID_T, "MilesGrantGolfWatchWidgets", WID_LIST, [WID_SRC, WID_FW, WID_RES], WID_GRP, WID_PKG_DEP, WID_PRODUCT,
                "com.apple.product-type.app-extension"))
o.append(target(LA_T, "MilesGrantGolfWidgets", LA_LIST, [LA_SRC, LA_FW, LA_RES], LA_GRP, LA_PKG_DEP, LA_PRODUCT,
                "com.apple.product-type.app-extension"))
o.append("/* End PBXNativeTarget section */\n\n")
o.append("/* Begin PBXProject section */\n")
o.append(f"""\t\t{PROJ} /* Project object */ = {{
\t\t\tisa = PBXProject;
\t\t\tattributes = {{
\t\t\t\tBuildIndependentTargetsInParallel = 1;
\t\t\t\tLastSwiftUpdateCheck = 2600;
\t\t\t\tLastUpgradeCheck = 2600;
\t\t\t\tTargetAttributes = {{
\t\t\t\t\t{IOS_T} = {{
\t\t\t\t\t\tCreatedOnToolsVersion = 26.0;
\t\t\t\t\t}};
\t\t\t\t\t{WATCH_T} = {{
\t\t\t\t\t\tCreatedOnToolsVersion = 26.0;
\t\t\t\t\t}};
\t\t\t\t\t{WID_T} = {{
\t\t\t\t\t\tCreatedOnToolsVersion = 26.0;
\t\t\t\t\t}};
\t\t\t\t\t{LA_T} = {{
\t\t\t\t\t\tCreatedOnToolsVersion = 26.0;
\t\t\t\t\t}};
\t\t\t\t}};
\t\t\t}};
\t\t\tbuildConfigurationList = {P_LIST};
\t\t\tdevelopmentRegion = en;
\t\t\thasScannedForEncodings = 0;
\t\t\tknownRegions = (
\t\t\t\ten,
\t\t\t\tBase,
\t\t\t);
\t\t\tmainGroup = {MAIN};
\t\t\tminimizedProjectReferenceProxies = 1;
\t\t\tpackageReferences = (
\t\t\t\t{PKG_REF} /* XCLocalSwiftPackageReference "MGGKit" */,
\t\t\t);
\t\t\tpreferredProjectObjectVersion = 77;
\t\t\tproductRefGroup = {PRODUCTS};
\t\t\tprojectDirPath = "";
\t\t\tprojectRoot = "";
\t\t\ttargets = (
\t\t\t\t{IOS_T},
\t\t\t\t{WATCH_T},
\t\t\t\t{WID_T},
\t\t\t\t{LA_T},
\t\t\t);
\t\t}};
""")
o.append("/* End PBXProject section */\n\n")
o.append("/* Begin PBXResourcesBuildPhase section */\n")
o.append(phase(IOS_RES, "PBXResourcesBuildPhase", "Resources"))
o.append(phase(W_RES, "PBXResourcesBuildPhase", "Resources"))
o.append(phase(WID_RES, "PBXResourcesBuildPhase", "Resources"))
o.append(phase(LA_RES, "PBXResourcesBuildPhase", "Resources"))
o.append("/* End PBXResourcesBuildPhase section */\n\n")
o.append("/* Begin PBXSourcesBuildPhase section */\n")
o.append(phase(IOS_SRC, "PBXSourcesBuildPhase", "Sources"))
o.append(phase(W_SRC, "PBXSourcesBuildPhase", "Sources"))
o.append(phase(WID_SRC, "PBXSourcesBuildPhase", "Sources"))
o.append(phase(LA_SRC, "PBXSourcesBuildPhase", "Sources"))
o.append("/* End PBXSourcesBuildPhase section */\n\n")
o.append("/* Begin PBXTargetDependency section */\n")
o.append(f"\t\t{DEP} = {{\n\t\t\tisa = PBXTargetDependency;\n\t\t\ttarget = {WATCH_T};\n\t\t\ttargetProxy = {PROXY};\n\t\t}};\n")
o.append(f"\t\t{WID_DEP} = {{\n\t\t\tisa = PBXTargetDependency;\n\t\t\ttarget = {WID_T};\n\t\t\ttargetProxy = {WID_PROXY};\n\t\t}};\n")
o.append(f"\t\t{LA_DEP} = {{\n\t\t\tisa = PBXTargetDependency;\n\t\t\ttarget = {LA_T};\n\t\t\ttargetProxy = {LA_PROXY};\n\t\t}};\n")
o.append("/* End PBXTargetDependency section */\n\n")
o.append("/* Begin XCBuildConfiguration section */\n")
o.append(cfg(P_DBG, "Debug", proj_dbg) + cfg(P_REL, "Release", proj_rel))
o.append(cfg(I_DBG, "Debug", ios) + cfg(I_REL, "Release", ios))
o.append(cfg(W_DBG, "Debug", watch) + cfg(W_REL, "Release", watch))
o.append(cfg(WID_DBG, "Debug", widget) + cfg(WID_REL, "Release", widget))
o.append(cfg(LA_DBG, "Debug", live_activity) + cfg(LA_REL, "Release", live_activity))
o.append("/* End XCBuildConfiguration section */\n\n")
o.append("/* Begin XCConfigurationList section */\n")
o.append(cfglist(P_LIST, 'PBXProject "MilesGrantGolf"', P_DBG, P_REL))
o.append(cfglist(I_LIST, 'PBXNativeTarget "MilesGrantGolf"', I_DBG, I_REL))
o.append(cfglist(W_LIST, 'PBXNativeTarget "MilesGrantGolfWatch"', W_DBG, W_REL))
o.append(cfglist(WID_LIST, 'PBXNativeTarget "MilesGrantGolfWatchWidgets"', WID_DBG, WID_REL))
o.append(cfglist(LA_LIST, 'PBXNativeTarget "MilesGrantGolfWidgets"', LA_DBG, LA_REL))
o.append("/* End XCConfigurationList section */\n\n")
o.append("/* Begin XCLocalSwiftPackageReference section */\n")
o.append(f"\t\t{PKG_REF} /* XCLocalSwiftPackageReference \"MGGKit\" */ = {{\n\t\t\tisa = XCLocalSwiftPackageReference;\n\t\t\trelativePath = MGGKit;\n\t\t}};\n")
o.append("/* End XCLocalSwiftPackageReference section */\n\n")
o.append("/* Begin XCSwiftPackageProductDependency section */\n")
for d in (IOS_PKG_DEP, WATCH_PKG_DEP, WID_PKG_DEP, LA_PKG_DEP):
    o.append(f"\t\t{d} /* MGGKit */ = {{\n\t\t\tisa = XCSwiftPackageProductDependency;\n\t\t\tproductName = MGGKit;\n\t\t}};\n")
o.append("/* End XCSwiftPackageProductDependency section */\n")
o.append(f"\t}};\n\trootObject = {PROJ} /* Project object */;\n}}\n")

here = os.path.dirname(os.path.abspath(__file__))
out = os.path.join(here, "..", "MilesGrantGolf.xcodeproj", "project.pbxproj")
os.makedirs(os.path.dirname(out), exist_ok=True)
open(out, "w").write("".join(o))
print("wrote", os.path.normpath(out))
