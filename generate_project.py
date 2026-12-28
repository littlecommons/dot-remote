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


sources, resources, source_refs = [], [], []
for filename in ("DotRemoteApp.swift", "ContentView.swift", "ScaleController.swift"):
    ref = obj(filename, "PBXFileReference", lastKnownFileType="sourcecode.swift", path=filename, sourceTree="<group>")
    source_refs.append(ref)
    sources.append(obj(filename + " build", "PBXBuildFile", fileRef=ref))
for filename, kind in (("Assets.xcassets", "folder.assetcatalog"), ("PrivacyInfo.xcprivacy", "text.xml")):
    ref = obj(filename, "PBXFileReference", lastKnownFileType=kind, path=filename, sourceTree="<group>")
    source_refs.append(ref)
    resources.append(obj(filename + " build", "PBXBuildFile", fileRef=ref))

package = obj("package", "XCLocalSwiftPackageReference", relativePath="ScaleCore")
product = obj("ScaleCore product", "XCSwiftPackageProductDependency", package=package, productName="ScaleCore")
framework = obj("ScaleCore framework", "PBXBuildFile", productRef=product)
sources_phase = obj("Sources", "PBXSourcesBuildPhase", buildActionMask="2147483647", files=sources, runOnlyForDeploymentPostprocessing="0")
frameworks_phase = obj("Frameworks", "PBXFrameworksBuildPhase", buildActionMask="2147483647", files=[framework], runOnlyForDeploymentPostprocessing="0")
resources_phase = obj("Resources", "PBXResourcesBuildPhase", buildActionMask="2147483647", files=resources, runOnlyForDeploymentPostprocessing="0")
app = obj("app", "PBXFileReference", explicitFileType="wrapper.application", includeInIndex="0", path="DotRemote.app", sourceTree="BUILT_PRODUCTS_DIR")
source_group = obj("Dot group", "PBXGroup", children=source_refs, path="Dot", sourceTree="<group>")
products = obj("Products group", "PBXGroup", children=[app], name="Products", sourceTree="<group>")
main_group = obj("Main group", "PBXGroup", children=[source_group, products], sourceTree="<group>")

project_configs, app_configs = [], []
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
    app_settings = {
        "PRODUCT_NAME": "$(TARGET_NAME)", "PRODUCT_BUNDLE_IDENTIFIER": "com.example.DotRemote",
        "CODE_SIGN_STYLE": "Automatic", "GENERATE_INFOPLIST_FILE": "YES",
        "SDKROOT": "iphoneos", "SUPPORTED_PLATFORMS": "iphoneos iphonesimulator macosx",
        "IPHONEOS_DEPLOYMENT_TARGET": "17.0", "MACOSX_DEPLOYMENT_TARGET": "14.0",
        "TARGETED_DEVICE_FAMILY": "1", "MARKETING_VERSION": "0.1.0", "CURRENT_PROJECT_VERSION": "1",
        "INFOPLIST_KEY_CFBundleDisplayName": "dot remote",
        "INFOPLIST_KEY_NSBluetoothAlwaysUsageDescription": "connect to your timemore dot to show live weight, flow and shot time, and send tare and timer controls.",
        "INFOPLIST_KEY_UILaunchScreen_Generation": "YES",
        "INFOPLIST_KEY_UIApplicationSupportsIndirectInputEvents": "YES",
        "INFOPLIST_KEY_UISupportedInterfaceOrientations_iPhone": "UIInterfaceOrientationPortrait UIInterfaceOrientationLandscapeLeft UIInterfaceOrientationLandscapeRight",
        "ASSETCATALOG_COMPILER_APPICON_NAME": "AppIcon",
        "ASSETCATALOG_COMPILER_APPICON_NAME[sdk=macosx*]": "",
        "LD_RUNPATH_SEARCH_PATHS": ["$(inherited)", "@executable_path/Frameworks"],
    }
    app_configs.append(obj("App " + name, "XCBuildConfiguration", buildSettings=app_settings, name=name))

project_config_list = obj("Project config list", "XCConfigurationList", buildConfigurations=project_configs, defaultConfigurationIsVisible="0", defaultConfigurationName="Release")
app_config_list = obj("App config list", "XCConfigurationList", buildConfigurations=app_configs, defaultConfigurationIsVisible="0", defaultConfigurationName="Release")
target = obj("DotRemote target", "PBXNativeTarget", buildConfigurationList=app_config_list,
             buildPhases=[sources_phase, frameworks_phase, resources_phase], buildRules=[], dependencies=[],
             name="DotRemote", packageProductDependencies=[product], productName="DotRemote",
             productReference=app, productType="com.apple.product-type.application")
project = obj("Project", "PBXProject", attributes={"BuildIndependentTargetsInParallel": "1", "LastSwiftUpdateCheck": "2700", "LastUpgradeCheck": "2700"},
              buildConfigurationList=project_config_list, compatibilityVersion="Xcode 14.0",
              developmentRegion="en", hasScannedForEncodings="0", knownRegions=["en", "Base"], mainGroup=main_group,
              packageReferences=[package], productRefGroup=products, projectDirPath="", projectRoot="", targets=[target])
folder = ROOT / "DotRemote.xcodeproj"
folder.mkdir(exist_ok=True)
(folder / "project.pbxproj").write_text("// !$*UTF8*$!\n" + encode({"archiveVersion": "1", "classes": {}, "objectVersion": "56", "objects": objects, "rootObject": project}) + "\n")
schemes = folder / "xcshareddata/xcschemes"
schemes.mkdir(parents=True, exist_ok=True)
(schemes / "DotRemote.xcscheme").write_text(f'''<?xml version="1.0" encoding="UTF-8"?>
<Scheme LastUpgradeVersion="2700" version="1.3">
  <BuildAction parallelizeBuildables="YES" buildImplicitDependencies="YES"><BuildActionEntries>
    <BuildActionEntry buildForTesting="YES" buildForRunning="YES" buildForProfiling="YES" buildForArchiving="YES" buildForAnalyzing="YES">
      <BuildableReference BuildableIdentifier="primary" BlueprintIdentifier="{target}" BuildableName="DotRemote.app" BlueprintName="DotRemote" ReferencedContainer="container:DotRemote.xcodeproj"/>
    </BuildActionEntry>
  </BuildActionEntries></BuildAction>
  <TestAction buildConfiguration="Debug" selectedDebuggerIdentifier="Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier="Xcode.IDEFoundation.Launcher.LLDB" shouldUseLaunchSchemeArgsEnv="YES"><Testables/></TestAction>
  <LaunchAction buildConfiguration="Debug" selectedDebuggerIdentifier="Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier="Xcode.IDEFoundation.Launcher.LLDB" launchStyle="0" useCustomWorkingDirectory="NO" ignoresPersistentStateOnLaunch="NO" debugDocumentVersioning="YES" debugServiceExtension="internal" allowLocationSimulation="YES">
    <BuildableProductRunnable runnableDebuggingMode="0"><BuildableReference BuildableIdentifier="primary" BlueprintIdentifier="{target}" BuildableName="DotRemote.app" BlueprintName="DotRemote" ReferencedContainer="container:DotRemote.xcodeproj"/></BuildableProductRunnable>
  </LaunchAction>
  <ProfileAction buildConfiguration="Release" shouldUseLaunchSchemeArgsEnv="YES" savedToolIdentifier="" useCustomWorkingDirectory="NO" debugDocumentVersioning="YES"><BuildableProductRunnable runnableDebuggingMode="0"><BuildableReference BuildableIdentifier="primary" BlueprintIdentifier="{target}" BuildableName="DotRemote.app" BlueprintName="DotRemote" ReferencedContainer="container:DotRemote.xcodeproj"/></BuildableProductRunnable></ProfileAction>
  <AnalyzeAction buildConfiguration="Debug"/>
  <ArchiveAction buildConfiguration="Release" revealArchiveInOrganizer="YES"/>
</Scheme>
''')
print(folder)
