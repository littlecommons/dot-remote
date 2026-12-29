#!/usr/bin/env python3
"""Regenerate the dependency-free Xcode project using only Python's stdlib."""
from pathlib import Path
import hashlib

ROOT = Path(__file__).resolve().parent
objects = {}


def uid(name):
    return hashlib.sha256(name.encode()).hexdigest()[:24].upper()


def obj(label, isa, **fields):
    key = uid(label)
    objects[key] = {"isa": isa, **fields}
    return key


def encode(value, level=0):
    pad = "\t" * level
    if isinstance(value, dict):
        return "{\n" + "".join("\t" * (level + 1) + encode(k) + " = " + encode(v, level + 1) + ";\n"
                                 for k, v in value.items()) + pad + "}"
    if isinstance(value, list):
        return "(\n" + "".join("\t" * (level + 1) + encode(v, level + 1) + ",\n" for v in value) + pad + ")"
    return '"' + str(value).replace("\\", "\\\\").replace('"', '\\"').replace("\n", "\\n") + '"'


TEAM = "U2WQ5695SA"
BUNDLE_ID = "com.matiasmoran.DotRemote"
VERSION, BUILD = "1.0", "1"
BLUETOOTH_USE = "connect to your scale to show live weight, flow and shot time, and send tare and timer controls."
KINDS = {".swift": "sourcecode.swift", ".xcassets": "folder.assetcatalog", ".xcprivacy": "text.xml", ".plist": "text.plist.xml"}

# Files by folder. Each target below picks the ones it compiles.
FOLDERS = {
    "Dot": ["DotRemoteApp.swift", "LittleCommonsIntro.swift", "ContentView.swift", "Theme.swift", "TargetRing.swift", "BrewGraph.swift", "RecipeView.swift", "ScreenLayout.swift", "SettingsView.swift", "SavedWeightsView.swift", "ConnectionView.swift", "ScaleController.swift", "BrewActivity.swift", "Assets.xcassets", "PrivacyInfo.xcprivacy", "Info.plist"],
    "DotWatch": ["DotWatchApp.swift", "WatchBrewScreen.swift", "WatchDoseScreen.swift", "WatchScaleScreen.swift", "Assets.xcassets"],
    "DotActivity": ["DotActivity.swift", "Info.plist"],
    "Shared": ["CalmPalette.swift", "BrewActivityAttributes.swift", "ScaleHandoff.swift", "SavedRecipe.swift"],
}


def file_label(folder, filename):
    # The app's original files keep their old identifiers, for small diffs.
    return filename if folder == "Dot" else folder + "/" + filename


refs, groups = {}, []
for folder, filenames in FOLDERS.items():
    for filename in filenames:
        refs[folder, filename] = obj(file_label(folder, filename), "PBXFileReference",
                                     lastKnownFileType=KINDS[Path(filename).suffix], path=filename, sourceTree="<group>")
    groups.append(obj(folder + " group", "PBXGroup", children=[refs[folder, f] for f in filenames], path=folder, sourceTree="<group>"))

package = obj("package", "XCLocalSwiftPackageReference", relativePath="ScaleCore")
PHASE = {"buildActionMask": "2147483647", "runOnlyForDeploymentPostprocessing": "0"}


def target(name, product, product_type, files, settings, uses_core, embeds=()):
    """The original app uses unprefixed labels so its identifiers do not change."""
    prefix = "" if name == "DotRemote" else name + " "
    builds = {".swift": [], "resource": []}
    for folder, filename in files:
        label = prefix + file_label(folder, filename) + " build"
        builds[".swift" if filename.endswith(".swift") else "resource"].append(
            obj(label, "PBXBuildFile", fileRef=refs[folder, filename]))
    core, frameworks = [], []
    if uses_core:
        core = [obj(prefix + "ScaleCore product", "XCSwiftPackageProductDependency", package=package, productName="ScaleCore")]
        frameworks = [obj(prefix + "ScaleCore framework", "PBXBuildFile", productRef=core[0])]
    phases = [obj(prefix + "Sources", "PBXSourcesBuildPhase", files=builds[".swift"], **PHASE),
              obj(prefix + "Frameworks", "PBXFrameworksBuildPhase", files=frameworks, **PHASE),
              obj(prefix + "Resources", "PBXResourcesBuildPhase", files=builds["resource"], **PHASE)]
    dependencies = []
    for child, child_product, title, path, spec in embeds:
        # The Mac development preview has neither a watch app nor extensions.
        embedded = obj(child + " embed file", "PBXBuildFile", fileRef=child_product, platformFilter="ios",
                       settings={"ATTRIBUTES": ["RemoveHeadersOnCopy"]})
        phases.append(obj(child + " embed", "PBXCopyFilesBuildPhase", name=title, dstPath=path, dstSubfolderSpec=spec, files=[embedded], **PHASE))
        proxy = obj(child + " proxy", "PBXContainerItemProxy", containerPortal=uid("Project"), proxyType="1",
                    remoteGlobalIDString=uid(child + " target"), remoteInfo=child)
        dependencies.append(obj(child + " dependency", "PBXTargetDependency", platformFilter="ios", target=uid(child + " target"), targetProxy=proxy))
    label = "App" if name == "DotRemote" else name
    configs = [obj(label + " " + config, "XCBuildConfiguration", buildSettings=settings, name=config) for config in ("Debug", "Release")]
    config_list = obj(label + " config list", "XCConfigurationList", buildConfigurations=configs,
                      defaultConfigurationIsVisible="0", defaultConfigurationName="Release")
    return obj(name + " target", "PBXNativeTarget", buildConfigurationList=config_list, buildPhases=phases, buildRules=[],
               dependencies=dependencies, name=name, packageProductDependencies=core, productName=name,
               productReference=product, productType=product_type)


def product_ref(label, filename, kind):
    return obj(label, "PBXFileReference", explicitFileType=kind, includeInIndex="0", path=filename, sourceTree="BUILT_PRODUCTS_DIR")


app = product_ref("app", "DotRemote.app", "wrapper.application")
watch_app = product_ref("watch app", "DotWatch.app", "wrapper.application")
extension = product_ref("activity extension", "DotActivity.appex", "wrapper.app-extension")
products = obj("Products group", "PBXGroup", children=[app, watch_app, extension], name="Products", sourceTree="<group>")
main_group = obj("Main group", "PBXGroup", children=[*groups, products], sourceTree="<group>")

project_configs = []
for name in ("Debug", "Release"):
    debug = name == "Debug"
    settings = {
        "CLANG_ENABLE_MODULES": "YES", "CLANG_ENABLE_OBJC_ARC": "YES",
        "SWIFT_VERSION": "6.0", "SWIFT_STRICT_CONCURRENCY": "complete",
        "SWIFT_APPROACHABLE_CONCURRENCY": "YES", "SWIFT_DEFAULT_ACTOR_ISOLATION": "MainActor",
        "ENABLE_USER_SCRIPT_SANDBOXING": "YES", "DEAD_CODE_STRIPPING": "YES",
        "SWIFT_OPTIMIZATION_LEVEL": "-Onone" if debug else "-Osize",
        "SWIFT_COMPILATION_MODE": "singlefile" if debug else "wholemodule",
        "SWIFT_ACTIVE_COMPILATION_CONDITIONS": "$(inherited) DEBUG" if debug else "$(inherited)",
        "DEBUG_INFORMATION_FORMAT": "dwarf" if debug else "dwarf-with-dsym",
        "ENABLE_TESTABILITY": "YES" if debug else "NO",
        "ONLY_ACTIVE_ARCH": "YES" if debug else "NO",
    }
    project_configs.append(obj("Project " + name, "XCBuildConfiguration", buildSettings=settings, name=name))


def common(bundle_id):
    return {
        "PRODUCT_NAME": "$(TARGET_NAME)", "PRODUCT_BUNDLE_IDENTIFIER": bundle_id,
        "CODE_SIGN_STYLE": "Automatic", "DEVELOPMENT_TEAM": TEAM, "GENERATE_INFOPLIST_FILE": "YES",
        "MARKETING_VERSION": VERSION, "CURRENT_PROJECT_VERSION": BUILD,
        "INFOPLIST_KEY_CFBundleDisplayName": "dot remote",
        # Export compliance: the app has no encryption of its own.
        "INFOPLIST_KEY_ITSAppUsesNonExemptEncryption": "NO",
    }


activity_target = target(
    "DotActivity", extension, "com.apple.product-type.app-extension",
    [("DotActivity", "DotActivity.swift"), ("Shared", "CalmPalette.swift"), ("Shared", "BrewActivityAttributes.swift")],
    {**common(BUNDLE_ID + ".activity"), "INFOPLIST_FILE": "DotActivity/Info.plist", "SKIP_INSTALL": "YES",
     "SDKROOT": "iphoneos", "SUPPORTED_PLATFORMS": "iphoneos iphonesimulator", "IPHONEOS_DEPLOYMENT_TARGET": "17.0",
     "TARGETED_DEVICE_FAMILY": "1,2", "APPLICATION_EXTENSION_API_ONLY": "YES",
     "LD_RUNPATH_SEARCH_PATHS": ["$(inherited)", "@executable_path/Frameworks", "@executable_path/../../Frameworks"]},
    uses_core=False)
watch_target = target(
    "DotWatch", watch_app, "com.apple.product-type.application",
    [("DotWatch", f) for f in FOLDERS["DotWatch"]] + [("Dot", "ScaleController.swift"), ("Dot", "PrivacyInfo.xcprivacy"),
     ("Shared", "CalmPalette.swift"), ("Shared", "ScaleHandoff.swift"), ("Shared", "SavedRecipe.swift")],
    {**common(BUNDLE_ID + ".watchkitapp"), "SKIP_INSTALL": "YES",
     "SDKROOT": "watchos", "SUPPORTED_PLATFORMS": "watchos watchsimulator", "WATCHOS_DEPLOYMENT_TARGET": "10.0",
     "TARGETED_DEVICE_FAMILY": "4",
     "INFOPLIST_KEY_WKCompanionAppBundleIdentifier": BUNDLE_ID,
     "INFOPLIST_KEY_WKRunsIndependentlyOfCompanionApp": "YES",
     "INFOPLIST_KEY_NSBluetoothAlwaysUsageDescription": BLUETOOTH_USE,
     "INFOPLIST_KEY_UISupportedInterfaceOrientations": "UIInterfaceOrientationPortrait",
     "ASSETCATALOG_COMPILER_APPICON_NAME": "AppIcon",
     "LD_RUNPATH_SEARCH_PATHS": ["$(inherited)", "@executable_path/Frameworks"]},
    uses_core=True)
app_target = target(
    "DotRemote", app, "com.apple.product-type.application",
    [("Dot", f) for f in FOLDERS["Dot"] if f != "Info.plist"] + [("Shared", "BrewActivityAttributes.swift"), ("Shared", "ScaleHandoff.swift"), ("Shared", "SavedRecipe.swift")],
    {**common(BUNDLE_ID),
     "SDKROOT": "iphoneos", "SUPPORTED_PLATFORMS": "iphoneos iphonesimulator macosx",
     "IPHONEOS_DEPLOYMENT_TARGET": "17.0", "MACOSX_DEPLOYMENT_TARGET": "14.0", "TARGETED_DEVICE_FAMILY": "1,2",
     "INFOPLIST_KEY_NSBluetoothAlwaysUsageDescription": BLUETOOTH_USE,
     "INFOPLIST_KEY_NSSupportsLiveActivities": "YES",
     "INFOPLIST_FILE": "Dot/Info.plist",
     "INFOPLIST_KEY_UIApplicationSupportsIndirectInputEvents": "YES",
     "INFOPLIST_KEY_UISupportedInterfaceOrientations_iPhone": "UIInterfaceOrientationPortrait UIInterfaceOrientationLandscapeLeft UIInterfaceOrientationLandscapeRight",
     "INFOPLIST_KEY_UISupportedInterfaceOrientations_iPad": "UIInterfaceOrientationPortrait UIInterfaceOrientationPortraitUpsideDown UIInterfaceOrientationLandscapeLeft UIInterfaceOrientationLandscapeRight",
     "ASSETCATALOG_COMPILER_APPICON_NAME": "AppIcon", "ASSETCATALOG_COMPILER_APPICON_NAME[sdk=macosx*]": "",
     "LD_RUNPATH_SEARCH_PATHS": ["$(inherited)", "@executable_path/Frameworks"]},
    uses_core=True,
    embeds=[("DotActivity", extension, "Embed Foundation Extensions", "", "13"),
            ("DotWatch", watch_app, "Embed Watch Content", "$(CONTENTS_FOLDER_PATH)/Watch", "16")])

project_config_list = obj("Project config list", "XCConfigurationList", buildConfigurations=project_configs, defaultConfigurationIsVisible="0", defaultConfigurationName="Release")
project = obj("Project", "PBXProject", attributes={"BuildIndependentTargetsInParallel": "1", "LastSwiftUpdateCheck": "2700", "LastUpgradeCheck": "2700"},
              buildConfigurationList=project_config_list, compatibilityVersion="Xcode 14.0",
              developmentRegion="en", hasScannedForEncodings="0", knownRegions=["en", "Base"], mainGroup=main_group,
              packageReferences=[package], productRefGroup=products, projectDirPath="", projectRoot="",
              targets=[app_target, watch_target, activity_target])
folder = ROOT / "DotRemote.xcodeproj"
folder.mkdir(exist_ok=True)
(folder / "project.pbxproj").write_text("// !$*UTF8*$!\n" + encode({"archiveVersion": "1", "classes": {}, "objectVersion": "56", "objects": objects, "rootObject": project}) + "\n")
schemes = folder / "xcshareddata/xcschemes"
schemes.mkdir(parents=True, exist_ok=True)
(schemes / "DotRemote.xcscheme").write_text(f'''<?xml version="1.0" encoding="UTF-8"?>
<Scheme LastUpgradeVersion="2700" version="1.3">
  <BuildAction parallelizeBuildables="YES" buildImplicitDependencies="YES"><BuildActionEntries>
    <BuildActionEntry buildForTesting="YES" buildForRunning="YES" buildForProfiling="YES" buildForArchiving="YES" buildForAnalyzing="YES">
      <BuildableReference BuildableIdentifier="primary" BlueprintIdentifier="{app_target}" BuildableName="DotRemote.app" BlueprintName="DotRemote" ReferencedContainer="container:DotRemote.xcodeproj"/>
    </BuildActionEntry>
  </BuildActionEntries></BuildAction>
  <TestAction buildConfiguration="Debug" selectedDebuggerIdentifier="Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier="Xcode.IDEFoundation.Launcher.LLDB" shouldUseLaunchSchemeArgsEnv="YES"><Testables/></TestAction>
  <LaunchAction buildConfiguration="Debug" selectedDebuggerIdentifier="Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier="Xcode.IDEFoundation.Launcher.LLDB" launchStyle="0" useCustomWorkingDirectory="NO" ignoresPersistentStateOnLaunch="NO" debugDocumentVersioning="YES" debugServiceExtension="internal" allowLocationSimulation="YES">
    <BuildableProductRunnable runnableDebuggingMode="0"><BuildableReference BuildableIdentifier="primary" BlueprintIdentifier="{app_target}" BuildableName="DotRemote.app" BlueprintName="DotRemote" ReferencedContainer="container:DotRemote.xcodeproj"/></BuildableProductRunnable>
  </LaunchAction>
  <ProfileAction buildConfiguration="Release" shouldUseLaunchSchemeArgsEnv="YES" savedToolIdentifier="" useCustomWorkingDirectory="NO" debugDocumentVersioning="YES"><BuildableProductRunnable runnableDebuggingMode="0"><BuildableReference BuildableIdentifier="primary" BlueprintIdentifier="{app_target}" BuildableName="DotRemote.app" BlueprintName="DotRemote" ReferencedContainer="container:DotRemote.xcodeproj"/></BuildableProductRunnable></ProfileAction>
  <AnalyzeAction buildConfiguration="Debug"/>
  <ArchiveAction buildConfiguration="Release" revealArchiveInOrganizer="YES"/>
</Scheme>
''')
print(folder)
