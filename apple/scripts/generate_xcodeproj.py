#!/usr/bin/env python3
"""
Deterministic Xcode project generator for khs social save (iOS + Share Extension + local KhsSocialSaveCore Swift Package).
Structured cleanly so Phase 2 (macOS app target) can be added cleanly later.
"""

import hashlib
import os

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
PROJ_DIR = os.path.join(ROOT, "KhsSocialSave.xcodeproj")
SCHEMES_DIR = os.path.join(PROJ_DIR, "xcshareddata", "xcschemes")


def uid(seed: str) -> str:
    return hashlib.md5(seed.encode("utf-8")).hexdigest()[:24].upper()


def rel(path: str) -> str:
    return os.path.relpath(path, ROOT).replace("\\", "/")


def main() -> None:
    os.makedirs(SCHEMES_DIR, exist_ok=True)

    app_swift_files = [
        "iOS/KhsSocialSaveApp/KhsSocialSaveApp.swift",
        "iOS/KhsSocialSaveApp/Services/PhotosExporter.swift",
        "iOS/KhsSocialSaveApp/Components/KhsComponents.swift",
        "iOS/KhsSocialSaveApp/Components/KhsBottomNavBar.swift",
        "iOS/KhsSocialSaveApp/Components/OfflineVideoPlayerView.swift",
        "iOS/KhsSocialSaveApp/Screens/HomeCollectionsScreen.swift",
        "iOS/KhsSocialSaveApp/Screens/CollectionDetailScreen.swift",
        "iOS/KhsSocialSaveApp/Screens/MediaDetailScreen.swift",
        "iOS/KhsSocialSaveApp/Screens/OfflineFilesScreen.swift",
        "iOS/KhsSocialSaveApp/Screens/SettingsScreen.swift",
    ]
    app_assets = "iOS/KhsSocialSaveApp/Assets.xcassets"
    app_info_plist = "iOS/KhsSocialSaveApp/Info.plist"
    app_entitlements = "iOS/KhsSocialSaveApp/KhsSocialSaveApp.entitlements"

    ext_swift_files = [
        "iOS/KhsShareExtension/ShareViewController.swift",
        "iOS/KhsShareExtension/ShareExtensionView.swift",
    ]
    ext_info_plist = "iOS/KhsShareExtension/Info.plist"
    ext_entitlements = "iOS/KhsShareExtension/KhsShareExtension.entitlements"

    font_files = [
        "iOS/Resources/Fonts/Estedad-Regular.ttf",
        "iOS/Resources/Fonts/Estedad-Medium.ttf",
        "iOS/Resources/Fonts/Estedad-SemiBold.ttf",
        "iOS/Resources/Fonts/Estedad-Bold.ttf",
        "iOS/Resources/Fonts/Estedad-ExtraBold.ttf",
    ]

    # Core IDs
    PROJECT_ID = uid("project")
    MAIN_GROUP_ID = uid("main_group")
    PRODUCTS_GROUP_ID = uid("products_group")
    APP_GROUP_ID = uid("group_app")
    EXT_GROUP_ID = uid("group_ext")
    FONTS_GROUP_ID = uid("group_fonts")

    APP_TARGET_ID = uid("target_app")
    EXT_TARGET_ID = uid("target_ext")
    APP_PRODUCT_ID = uid("product_app")
    EXT_PRODUCT_ID = uid("product_ext")

    PKG_REF_ID = uid("local_pkg_core")
    PKG_PROD_APP_ID = uid("pkg_prod_app")
    PKG_PROD_EXT_ID = uid("pkg_prod_ext")
    PKG_BUILD_APP_ID = uid("pkg_build_app")
    PKG_BUILD_EXT_ID = uid("pkg_build_ext")

    APP_SOURCES_PHASE = uid("phase_app_sources")
    APP_FRAMEWORKS_PHASE = uid("phase_app_frameworks")
    APP_RESOURCES_PHASE = uid("phase_app_resources")
    APP_EMBED_EXT_PHASE = uid("phase_app_embed_ext")

    EXT_SOURCES_PHASE = uid("phase_ext_sources")
    EXT_FRAMEWORKS_PHASE = uid("phase_ext_frameworks")
    EXT_RESOURCES_PHASE = uid("phase_ext_resources")

    DEP_PROXY_ID = uid("dep_proxy_ext")
    TARGET_DEP_ID = uid("target_dep_ext")
    EMBED_EXT_BUILD_FILE_ID = uid("embed_ext_build_file")

    PROJ_CFG_LIST = uid("cfglist_proj")
    PROJ_CFG_DEBUG = uid("cfg_proj_debug")
    PROJ_CFG_RELEASE = uid("cfg_proj_release")

    APP_CFG_LIST = uid("cfglist_app")
    APP_CFG_DEBUG = uid("cfg_app_debug")
    APP_CFG_RELEASE = uid("cfg_app_release")

    EXT_CFG_LIST = uid("cfglist_ext")
    EXT_CFG_DEBUG = uid("cfg_ext_debug")
    EXT_CFG_RELEASE = uid("cfg_ext_release")

    # Build file & file reference tables
    file_refs = []
    build_files = []

    def add_file_ref(path: str, file_type: str) -> str:
        fid = uid(f"fref:{path}")
        name = os.path.basename(path)
        file_refs.append(
            f'\t\t{fid} /* {name} */ = {{isa = PBXFileReference; lastKnownFileType = {file_type}; name = "{name}"; path = "{path}"; sourceTree = "<group>"; }};'
        )
        return fid

    app_source_bf_ids = []
    app_group_children = []
    for p in app_swift_files:
        fid = add_file_ref(p, "sourcecode.swift")
        bfid = uid(f"bf:app:{p}")
        name = os.path.basename(p)
        build_files.append(f"\t\t{bfid} /* {name} in Sources */ = {{isa = PBXBuildFile; fileRef = {fid} /* {name} */; }};")
        app_source_bf_ids.append((bfid, name))
        app_group_children.append((fid, name))

    # App Assets, Info.plist, Entitlements
    assets_fid = add_file_ref(app_assets, "folder.assetcatalog")
    assets_bfid = uid(f"bf:app:{app_assets}")
    build_files.append(f"\t\t{assets_bfid} /* Assets.xcassets in Resources */ = {{isa = PBXBuildFile; fileRef = {assets_fid} /* Assets.xcassets */; }};")
    app_group_children.append((assets_fid, "Assets.xcassets"))

    app_info_fid = add_file_ref(app_info_plist, "text.plist.xml")
    app_ent_fid = add_file_ref(app_entitlements, "text.plist.entitlements")
    app_group_children.append((app_info_fid, "Info.plist"))
    app_group_children.append((app_ent_fid, "KhsSocialSaveApp.entitlements"))

    # Share Extension files
    ext_source_bf_ids = []
    ext_group_children = []
    for p in ext_swift_files:
        fid = add_file_ref(p, "sourcecode.swift")
        bfid = uid(f"bf:ext:{p}")
        name = os.path.basename(p)
        build_files.append(f"\t\t{bfid} /* {name} in Sources */ = {{isa = PBXBuildFile; fileRef = {fid} /* {name} */; }};")
        ext_source_bf_ids.append((bfid, name))
        ext_group_children.append((fid, name))

    ext_info_fid = add_file_ref(ext_info_plist, "text.plist.xml")
    ext_ent_fid = add_file_ref(ext_entitlements, "text.plist.entitlements")
    ext_group_children.append((ext_info_fid, "Info.plist"))
    ext_group_children.append((ext_ent_fid, "KhsShareExtension.entitlements"))

    # Fonts (bundled into BOTH main app & share extension)
    app_resource_bf_ids = [(assets_bfid, "Assets.xcassets")]
    ext_resource_bf_ids = []
    font_group_children = []
    for p in font_files:
        fid = add_file_ref(p, "file")
        name = os.path.basename(p)
        font_group_children.append((fid, name))

        bf_app = uid(f"bf:app:{p}")
        build_files.append(f"\t\t{bf_app} /* {name} in Resources */ = {{isa = PBXBuildFile; fileRef = {fid} /* {name} */; }};")
        app_resource_bf_ids.append((bf_app, name))

        bf_ext = uid(f"bf:ext:{p}")
        build_files.append(f"\t\t{bf_ext} /* {name} in Resources */ = {{isa = PBXBuildFile; fileRef = {fid} /* {name} */; }};")
        ext_resource_bf_ids.append((bf_ext, name))

    # Package product build files & embedded extension build file
    build_files.append(f"\t\t{PKG_BUILD_APP_ID} /* KhsSocialSaveCore in Frameworks */ = {{isa = PBXBuildFile; productRef = {PKG_PROD_APP_ID} /* KhsSocialSaveCore */; }};")
    build_files.append(f"\t\t{PKG_BUILD_EXT_ID} /* KhsSocialSaveCore in Frameworks */ = {{isa = PBXBuildFile; productRef = {PKG_PROD_EXT_ID} /* KhsSocialSaveCore */; }};")
    build_files.append(
        f"\t\t{EMBED_EXT_BUILD_FILE_ID} /* KhsShareExtension.appex in Embed Foundation Extensions */ = {{isa = PBXBuildFile; fileRef = {EXT_PRODUCT_ID} /* KhsShareExtension.appex */; settings = {{ATTRIBUTES = (RemoveHeadersOnCopy, ); }}; }};"
    )

    # Product file references
    file_refs.append(f'\t\t{APP_PRODUCT_ID} /* KhsSocialSave.app */ = {{isa = PBXFileReference; explicitFileType = wrapper.application; includeInIndex = 0; path = KhsSocialSave.app; sourceTree = BUILT_PRODUCTS_DIR; }};')
    file_refs.append(f'\t\t{EXT_PRODUCT_ID} /* KhsShareExtension.appex */ = {{isa = PBXFileReference; explicitFileType = "wrapper.app-extension"; includeInIndex = 0; path = KhsShareExtension.appex; sourceTree = BUILT_PRODUCTS_DIR; }};')

    def fmt_list(items):
        return "\n".join(f"\t\t\t\t{i} /* {n} */," for i, n in items)

    pbxproj = f"""// !$*UTF8*$!
{{
	archiveVersion = 1;
	classes = {{
	}};
	objectVersion = 56;
	objects = {{

/* Begin PBXBuildFile section */
{chr(10).join(build_files)}
/* End PBXBuildFile section */

/* Begin PBXContainerItemProxy section */
		{DEP_PROXY_ID} /* PBXContainerItemProxy */ = {{
			isa = PBXContainerItemProxy;
			containerPortal = {PROJECT_ID} /* Project object */;
			proxyType = 1;
			remoteGlobalIDString = {EXT_TARGET_ID};
			remoteInfo = KhsShareExtension;
		}};
/* End PBXContainerItemProxy section */

/* Begin PBXCopyFilesBuildPhase section */
		{APP_EMBED_EXT_PHASE} /* Embed Foundation Extensions */ = {{
			isa = PBXCopyFilesBuildPhase;
			buildActionMask = 2147483647;
			dstPath = "";
			dstSubfolderSpec = 13;
			files = (
				{EMBED_EXT_BUILD_FILE_ID} /* KhsShareExtension.appex in Embed Foundation Extensions */,
			);
			name = "Embed Foundation Extensions";
			runOnlyForDeploymentPostprocessing = 0;
		}};
/* End PBXCopyFilesBuildPhase section */

/* Begin PBXFileReference section */
{chr(10).join(file_refs)}
/* End PBXFileReference section */

/* Begin PBXFrameworksBuildPhase section */
		{APP_FRAMEWORKS_PHASE} /* Frameworks */ = {{
			isa = PBXFrameworksBuildPhase;
			buildActionMask = 2147483647;
			files = (
				{PKG_BUILD_APP_ID} /* KhsSocialSaveCore in Frameworks */,
			);
			runOnlyForDeploymentPostprocessing = 0;
		}};
		{EXT_FRAMEWORKS_PHASE} /* Frameworks */ = {{
			isa = PBXFrameworksBuildPhase;
			buildActionMask = 2147483647;
			files = (
				{PKG_BUILD_EXT_ID} /* KhsSocialSaveCore in Frameworks */,
			);
			runOnlyForDeploymentPostprocessing = 0;
		}};
/* End PBXFrameworksBuildPhase section */

/* Begin PBXGroup section */
		{MAIN_GROUP_ID} = {{
			isa = PBXGroup;
			children = (
				{APP_GROUP_ID} /* KhsSocialSaveApp */,
				{EXT_GROUP_ID} /* KhsShareExtension */,
				{FONTS_GROUP_ID} /* Fonts */,
				{PRODUCTS_GROUP_ID} /* Products */,
			);
			sourceTree = "<group>";
		}};
		{PRODUCTS_GROUP_ID} /* Products */ = {{
			isa = PBXGroup;
			children = (
				{APP_PRODUCT_ID} /* KhsSocialSave.app */,
				{EXT_PRODUCT_ID} /* KhsShareExtension.appex */,
			);
			name = Products;
			sourceTree = "<group>";
		}};
		{APP_GROUP_ID} /* KhsSocialSaveApp */ = {{
			isa = PBXGroup;
			children = (
{fmt_list(app_group_children)}
			);
			name = KhsSocialSaveApp;
			sourceTree = "<group>";
		}};
		{EXT_GROUP_ID} /* KhsShareExtension */ = {{
			isa = PBXGroup;
			children = (
{fmt_list(ext_group_children)}
			);
			name = KhsShareExtension;
			sourceTree = "<group>";
		}};
		{FONTS_GROUP_ID} /* Fonts */ = {{
			isa = PBXGroup;
			children = (
{fmt_list(font_group_children)}
			);
			name = Fonts;
			sourceTree = "<group>";
		}};
/* End PBXGroup section */

/* Begin PBXNativeTarget section */
		{APP_TARGET_ID} /* KhsSocialSave */ = {{
			isa = PBXNativeTarget;
			buildConfigurationList = {APP_CFG_LIST} /* Build configuration list for PBXNativeTarget "KhsSocialSave" */;
			buildPhases = (
				{APP_SOURCES_PHASE} /* Sources */,
				{APP_FRAMEWORKS_PHASE} /* Frameworks */,
				{APP_RESOURCES_PHASE} /* Resources */,
				{APP_EMBED_EXT_PHASE} /* Embed Foundation Extensions */,
			);
			buildRules = (
			);
			dependencies = (
				{TARGET_DEP_ID} /* PBXTargetDependency */,
			);
			name = KhsSocialSave;
			packageProductDependencies = (
				{PKG_PROD_APP_ID} /* KhsSocialSaveCore */,
			);
			productName = KhsSocialSave;
			productReference = {APP_PRODUCT_ID} /* KhsSocialSave.app */;
			productType = "com.apple.product-type.application";
		}};
		{EXT_TARGET_ID} /* KhsShareExtension */ = {{
			isa = PBXNativeTarget;
			buildConfigurationList = {EXT_CFG_LIST} /* Build configuration list for PBXNativeTarget "KhsShareExtension" */;
			buildPhases = (
				{EXT_SOURCES_PHASE} /* Sources */,
				{EXT_FRAMEWORKS_PHASE} /* Frameworks */,
				{EXT_RESOURCES_PHASE} /* Resources */,
			);
			buildRules = (
			);
			dependencies = (
			);
			name = KhsShareExtension;
			packageProductDependencies = (
				{PKG_PROD_EXT_ID} /* KhsSocialSaveCore */,
			);
			productName = KhsShareExtension;
			productReference = {EXT_PRODUCT_ID} /* KhsShareExtension.appex */;
			productType = "com.apple.product-type.app-extension";
		}};
/* End PBXNativeTarget section */

/* Begin PBXProject section */
		{PROJECT_ID} /* Project object */ = {{
			isa = PBXProject;
			attributes = {{
				BuildIndependentTargetsInParallel = 1;
				LastSwiftUpdateCheck = 1600;
				LastUpgradeCheck = 1600;
				TargetAttributes = {{
					{APP_TARGET_ID} = {{
						CreatedOnToolsVersion = 16.0;
					}};
					{EXT_TARGET_ID} = {{
						CreatedOnToolsVersion = 16.0;
					}};
				}};
			}};
			buildConfigurationList = {PROJ_CFG_LIST} /* Build configuration list for PBXProject "KhsSocialSave" */;
			compatibilityVersion = "Xcode 14.0";
			developmentRegion = fa;
			hasScannedForEncodings = 0;
			knownRegions = (
				fa,
				en,
				Base,
			);
			mainGroup = {MAIN_GROUP_ID};
			packageReferences = (
				{PKG_REF_ID} /* XCLocalSwiftPackageReference "KhsSocialSaveCore" */,
			);
			productRefGroup = {PRODUCTS_GROUP_ID} /* Products */;
			projectDirPath = "";
			projectRoot = "";
			targets = (
				{APP_TARGET_ID} /* KhsSocialSave */,
				{EXT_TARGET_ID} /* KhsShareExtension */,
			);
		}};
/* End PBXProject section */

/* Begin PBXResourcesBuildPhase section */
		{APP_RESOURCES_PHASE} /* Resources */ = {{
			isa = PBXResourcesBuildPhase;
			buildActionMask = 2147483647;
			files = (
{fmt_list(app_resource_bf_ids)}
			);
			runOnlyForDeploymentPostprocessing = 0;
		}};
		{EXT_RESOURCES_PHASE} /* Resources */ = {{
			isa = PBXResourcesBuildPhase;
			buildActionMask = 2147483647;
			files = (
{fmt_list(ext_resource_bf_ids)}
			);
			runOnlyForDeploymentPostprocessing = 0;
		}};
/* End PBXResourcesBuildPhase section */

/* Begin PBXSourcesBuildPhase section */
		{APP_SOURCES_PHASE} /* Sources */ = {{
			isa = PBXSourcesBuildPhase;
			buildActionMask = 2147483647;
			files = (
{fmt_list(app_source_bf_ids)}
			);
			runOnlyForDeploymentPostprocessing = 0;
		}};
		{EXT_SOURCES_PHASE} /* Sources */ = {{
			isa = PBXSourcesBuildPhase;
			buildActionMask = 2147483647;
			files = (
{fmt_list(ext_source_bf_ids)}
			);
			runOnlyForDeploymentPostprocessing = 0;
		}};
/* End PBXSourcesBuildPhase section */

/* Begin PBXTargetDependency section */
		{TARGET_DEP_ID} /* PBXTargetDependency */ = {{
			isa = PBXTargetDependency;
			target = {EXT_TARGET_ID} /* KhsShareExtension */;
			targetProxy = {DEP_PROXY_ID} /* PBXContainerItemProxy */;
		}};
/* End PBXTargetDependency section */

/* Begin XCBuildConfiguration section */
		{PROJ_CFG_DEBUG} /* Debug */ = {{
			isa = XCBuildConfiguration;
			buildSettings = {{
				ALWAYS_SEARCH_USER_PATHS = NO;
				CLANG_ENABLE_MODULES = YES;
				CLANG_ENABLE_OBJC_ARC = YES;
				COPY_PHASE_STRIP = NO;
				DEBUG_INFORMATION_FORMAT = dwarf;
				ENABLE_STRICT_OBJC_MSGSEND = YES;
				ENABLE_TESTABILITY = YES;
				GCC_OPTIMIZATION_LEVEL = 0;
				IPHONEOS_DEPLOYMENT_TARGET = 17.0;
				MTL_ENABLE_DEBUG_INFO = INCLUDE_SOURCE;
				ONLY_ACTIVE_ARCH = YES;
				SDKROOT = iphoneos;
				SWIFT_ACTIVE_COMPILATION_CONDITIONS = "DEBUG $(inherited)";
				SWIFT_OPTIMIZATION_LEVEL = "-Onone";
				SWIFT_VERSION = 5.0;
			}};
			name = Debug;
		}};
		{PROJ_CFG_RELEASE} /* Release */ = {{
			isa = XCBuildConfiguration;
			buildSettings = {{
				ALWAYS_SEARCH_USER_PATHS = NO;
				CLANG_ENABLE_MODULES = YES;
				CLANG_ENABLE_OBJC_ARC = YES;
				COPY_PHASE_STRIP = NO;
				DEBUG_INFORMATION_FORMAT = "dwarf-with-dsym";
				ENABLE_NS_ASSERTIONS = NO;
				ENABLE_STRICT_OBJC_MSGSEND = YES;
				IPHONEOS_DEPLOYMENT_TARGET = 17.0;
				SDKROOT = iphoneos;
				SWIFT_COMPILATION_MODE = wholemodule;
				SWIFT_VERSION = 5.0;
				VALIDATE_PRODUCT = YES;
			}};
			name = Release;
		}};
		{APP_CFG_DEBUG} /* Debug */ = {{
			isa = XCBuildConfiguration;
			buildSettings = {{
				ASSETCATALOG_COMPILER_ACCENT_COLOR_NAME = AccentColor;
				ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon;
				CODE_SIGN_ENTITLEMENTS = "{app_entitlements}";
				CODE_SIGN_STYLE = Automatic;
				CURRENT_PROJECT_VERSION = 160;
				GENERATE_INFOPLIST_FILE = NO;
				INFOPLIST_FILE = "{app_info_plist}";
				LD_RUNPATH_SEARCH_PATHS = (
					"$(inherited)",
					"@executable_path/Frameworks",
				);
				MARKETING_VERSION = 1.6.0;
				PRODUCT_BUNDLE_IDENTIFIER = ir.khs.save;
				PRODUCT_NAME = "$(TARGET_NAME)";
				SWIFT_EMIT_LOC_STRINGS = YES;
				TARGETED_DEVICE_FAMILY = "1,2";
			}};
			name = Debug;
		}};
		{APP_CFG_RELEASE} /* Release */ = {{
			isa = XCBuildConfiguration;
			buildSettings = {{
				ASSETCATALOG_COMPILER_ACCENT_COLOR_NAME = AccentColor;
				ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon;
				CODE_SIGN_ENTITLEMENTS = "{app_entitlements}";
				CODE_SIGN_STYLE = Automatic;
				CURRENT_PROJECT_VERSION = 160;
				GENERATE_INFOPLIST_FILE = NO;
				INFOPLIST_FILE = "{app_info_plist}";
				LD_RUNPATH_SEARCH_PATHS = (
					"$(inherited)",
					"@executable_path/Frameworks",
				);
				MARKETING_VERSION = 1.6.0;
				PRODUCT_BUNDLE_IDENTIFIER = ir.khs.save;
				PRODUCT_NAME = "$(TARGET_NAME)";
				SWIFT_EMIT_LOC_STRINGS = YES;
				TARGETED_DEVICE_FAMILY = "1,2";
			}};
			name = Release;
		}};
		{EXT_CFG_DEBUG} /* Debug */ = {{
			isa = XCBuildConfiguration;
			buildSettings = {{
				APPLICATION_EXTENSION_API_ONLY = YES;
				CODE_SIGN_ENTITLEMENTS = "{ext_entitlements}";
				CODE_SIGN_STYLE = Automatic;
				CURRENT_PROJECT_VERSION = 160;
				GENERATE_INFOPLIST_FILE = NO;
				INFOPLIST_FILE = "{ext_info_plist}";
				LD_RUNPATH_SEARCH_PATHS = (
					"$(inherited)",
					"@executable_path/Frameworks",
					"@executable_path/../../Frameworks",
				);
				MARKETING_VERSION = 1.6.0;
				PRODUCT_BUNDLE_IDENTIFIER = ir.khs.save.share;
				PRODUCT_NAME = "$(TARGET_NAME)";
				SKIP_INSTALL = YES;
				SWIFT_EMIT_LOC_STRINGS = YES;
				TARGETED_DEVICE_FAMILY = "1,2";
			}};
			name = Debug;
		}};
		{EXT_CFG_RELEASE} /* Release */ = {{
			isa = XCBuildConfiguration;
			buildSettings = {{
				APPLICATION_EXTENSION_API_ONLY = YES;
				CODE_SIGN_ENTITLEMENTS = "{ext_entitlements}";
				CODE_SIGN_STYLE = Automatic;
				CURRENT_PROJECT_VERSION = 160;
				GENERATE_INFOPLIST_FILE = NO;
				INFOPLIST_FILE = "{ext_info_plist}";
				LD_RUNPATH_SEARCH_PATHS = (
					"$(inherited)",
					"@executable_path/Frameworks",
					"@executable_path/../../Frameworks",
				);
				MARKETING_VERSION = 1.6.0;
				PRODUCT_BUNDLE_IDENTIFIER = ir.khs.save.share;
				PRODUCT_NAME = "$(TARGET_NAME)";
				SKIP_INSTALL = YES;
				SWIFT_EMIT_LOC_STRINGS = YES;
				TARGETED_DEVICE_FAMILY = "1,2";
			}};
			name = Release;
		}};
/* End XCBuildConfiguration section */

/* Begin XCConfigurationList section */
		{PROJ_CFG_LIST} /* Build configuration list for PBXProject "KhsSocialSave" */ = {{
			isa = XCConfigurationList;
			buildConfigurations = (
				{PROJ_CFG_DEBUG} /* Debug */,
				{PROJ_CFG_RELEASE} /* Release */,
			);
			defaultConfigurationIsVisible = 0;
			defaultConfigurationName = Release;
		}};
		{APP_CFG_LIST} /* Build configuration list for PBXNativeTarget "KhsSocialSave" */ = {{
			isa = XCConfigurationList;
			buildConfigurations = (
				{APP_CFG_DEBUG} /* Debug */,
				{APP_CFG_RELEASE} /* Release */,
			);
			defaultConfigurationIsVisible = 0;
			defaultConfigurationName = Release;
		}};
		{EXT_CFG_LIST} /* Build configuration list for PBXNativeTarget "KhsShareExtension" */ = {{
			isa = XCConfigurationList;
			buildConfigurations = (
				{EXT_CFG_DEBUG} /* Debug */,
				{EXT_CFG_RELEASE} /* Release */,
			);
			defaultConfigurationIsVisible = 0;
			defaultConfigurationName = Release;
		}};
/* End XCConfigurationList section */

/* Begin XCLocalSwiftPackageReference section */
		{PKG_REF_ID} /* XCLocalSwiftPackageReference "KhsSocialSaveCore" */ = {{
			isa = XCLocalSwiftPackageReference;
			relativePath = KhsSocialSaveCore;
		}};
/* End XCLocalSwiftPackageReference section */

/* Begin XCSwiftPackageProductDependency section */
		{PKG_PROD_APP_ID} /* KhsSocialSaveCore */ = {{
			isa = XCSwiftPackageProductDependency;
			package = {PKG_REF_ID} /* XCLocalSwiftPackageReference "KhsSocialSaveCore" */;
			productName = KhsSocialSaveCore;
		}};
		{PKG_PROD_EXT_ID} /* KhsSocialSaveCore */ = {{
			isa = XCSwiftPackageProductDependency;
			package = {PKG_REF_ID} /* XCLocalSwiftPackageReference "KhsSocialSaveCore" */;
			productName = KhsSocialSaveCore;
		}};
/* End XCSwiftPackageProductDependency section */
	}};
	rootObject = {PROJECT_ID} /* Project object */;
}}
"""

    with open(os.path.join(PROJ_DIR, "project.pbxproj"), "w", encoding="utf-8") as f:
        f.write(pbxproj)

    # Shared Scheme for KhsSocialSave (iOS App + Share Extension)
    scheme_xml = f"""<?xml version="1.0" encoding="UTF-8"?>
<Scheme
   LastUpgradeVersion = "1600"
   version = "1.7">
   <BuildAction
      parallelizeBuildables = "YES"
      buildImplicitDependencies = "YES">
      <BuildActionEntries>
         <BuildActionEntry
            buildForTesting = "YES"
            buildForRunning = "YES"
            buildForProfiling = "YES"
            buildForArchiving = "YES"
            buildForAnalyzing = "YES">
            <BuildableReference
               BuildableIdentifier = "primary"
               BlueprintIdentifier = "{APP_TARGET_ID}"
               BuildableName = "KhsSocialSave.app"
               BlueprintName = "KhsSocialSave"
               ReferencedContainer = "container:KhsSocialSave.xcodeproj">
            </BuildableReference>
         </BuildActionEntry>
         <BuildActionEntry
            buildForTesting = "YES"
            buildForRunning = "YES"
            buildForProfiling = "YES"
            buildForArchiving = "YES"
            buildForAnalyzing = "YES">
            <BuildableReference
               BuildableIdentifier = "primary"
               BlueprintIdentifier = "{EXT_TARGET_ID}"
               BuildableName = "KhsShareExtension.appex"
               BlueprintName = "KhsShareExtension"
               ReferencedContainer = "container:KhsSocialSave.xcodeproj">
            </BuildableReference>
         </BuildActionEntry>
      </BuildActionEntries>
   </BuildAction>
   <TestAction
      buildConfiguration = "Debug"
      selectedDebuggerIdentifier = "Xcode.DebuggerFoundation.Debugger.LLDB"
      selectedLauncherIdentifier = "Xcode.DebuggerFoundation.Launcher.LLDB"
      shouldUseLaunchSchemeArgsEnv = "YES">
      <Testables>
      </Testables>
   </TestAction>
   <LaunchAction
      buildConfiguration = "Debug"
      selectedDebuggerIdentifier = "Xcode.DebuggerFoundation.Debugger.LLDB"
      selectedLauncherIdentifier = "Xcode.DebuggerFoundation.Launcher.LLDB"
      launchStyle = "0"
      useCustomWorkingDirectory = "NO"
      ignoresPersistentStateOnLaunch = "NO"
      debugDocumentVersioning = "YES"
      debugServiceExtension = "internal"
      allowLocationSimulation = "YES">
      <BuildableProductRunnable
         runnableDebuggingMode = "0">
         <BuildableReference
            BuildableIdentifier = "primary"
            BlueprintIdentifier = "{APP_TARGET_ID}"
            BuildableName = "KhsSocialSave.app"
            BlueprintName = "KhsSocialSave"
            ReferencedContainer = "container:KhsSocialSave.xcodeproj">
         </BuildableReference>
      </BuildableProductRunnable>
   </LaunchAction>
   <ProfileAction
      buildConfiguration = "Release"
      shouldUseLaunchSchemeArgsEnv = "YES"
      savedToolIdentifier = ""
      useCustomWorkingDirectory = "NO"
      debugDocumentVersioning = "YES">
      <BuildableProductRunnable
         runnableDebuggingMode = "0">
         <BuildableReference
            BuildableIdentifier = "primary"
            BlueprintIdentifier = "{APP_TARGET_ID}"
            BuildableName = "KhsSocialSave.app"
            BlueprintName = "KhsSocialSave"
            ReferencedContainer = "container:KhsSocialSave.xcodeproj">
         </BuildableReference>
      </BuildableProductRunnable>
   </ProfileAction>
   <AnalyzeAction
      buildConfiguration = "Debug">
   </AnalyzeAction>
   <ArchiveAction
      buildConfiguration = "Release"
      revealArchiveInOrganizer = "YES">
   </ArchiveAction>
</Scheme>
"""
    with open(os.path.join(SCHEMES_DIR, "KhsSocialSave.xcscheme"), "w", encoding="utf-8") as f:
        f.write(scheme_xml)

    print("Generated KhsSocialSave.xcodeproj successfully.")


if __name__ == "__main__":
    main()
