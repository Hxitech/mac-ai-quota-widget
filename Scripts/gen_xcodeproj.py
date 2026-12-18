#!/usr/bin/env python3
"""Generate a clean LocalQuotaPanel.xcodeproj with Main App + WidgetKit Extension targets."""

from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
PROJ = ROOT / "LocalQuotaPanel.xcodeproj"
PROJ.mkdir(exist_ok=True)

PBX = r"""// !$*UTF8*$!
{
	archiveVersion = 1;
	classes = {};
	objectVersion = 56;
	objects = {

/* Begin PBXBuildFile section */
		B1000001 /* QuotaReading.swift in Sources */ = {isa = PBXBuildFile; fileRef = F1000001; };
		B1000002 /* QuotaRingViews.swift in Sources */ = {isa = PBXBuildFile; fileRef = F1000002; };
		B1000003 /* PanelModel.swift in Sources */ = {isa = PBXBuildFile; fileRef = F1000003; };
		B1000004 /* PanelView.swift in Sources */ = {isa = PBXBuildFile; fileRef = F1000004; };
		B1000005 /* App.swift in Sources */ = {isa = PBXBuildFile; fileRef = F1000005; };
		B1000006 /* collect.py in Resources */ = {isa = PBXBuildFile; fileRef = F1000006; };
		B1000007 /* LocalQuotaWidget.appex in Embed Foundation Extensions */ = {isa = PBXBuildFile; fileRef = F1000011; settings = {ATTRIBUTES = (RemoveHeadersOnCopy, ); }; };
		B1000008 /* WidgetKit.framework in Frameworks */ = {isa = PBXBuildFile; fileRef = F1000012; };
		B1000009 /* SwiftUI.framework in Frameworks */ = {isa = PBXBuildFile; fileRef = F1000013; };
		B2000001 /* QuotaReading.swift in Sources */ = {isa = PBXBuildFile; fileRef = F1000001; };
		B2000002 /* QuotaRingViews.swift in Sources */ = {isa = PBXBuildFile; fileRef = F1000002; };
		B2000003 /* LocalQuotaWidget.swift in Sources */ = {isa = PBXBuildFile; fileRef = F1000007; };
		B2000004 /* WidgetKit.framework in Frameworks */ = {isa = PBXBuildFile; fileRef = F1000012; };
		B2000005 /* SwiftUI.framework in Frameworks */ = {isa = PBXBuildFile; fileRef = F1000013; };
/* End PBXBuildFile section */

/* Begin PBXContainerItemProxy section */
		C1000001 /* PBXContainerItemProxy */ = {
			isa = PBXContainerItemProxy;
			containerPortal = P1000001 /* Project object */;
			proxyType = 1;
			remoteGlobalIDString = T2000001;
			remoteInfo = LocalQuotaWidget;
		};
/* End PBXContainerItemProxy section */

/* Begin PBXCopyFilesBuildPhase section */
		D1000001 /* Embed Foundation Extensions */ = {
			isa = PBXCopyFilesBuildPhase;
			buildActionMask = 2147483647;
			dstPath = "";
			dstSubfolderSpec = 13;
			files = (
				B1000007 /* LocalQuotaWidget.appex in Embed Foundation Extensions */,
			);
			name = "Embed Foundation Extensions";
			runOnlyForDeploymentPostprocessing = 0;
		};
/* End PBXCopyFilesBuildPhase section */

/* Begin PBXFileReference section */
		F1000001 /* QuotaReading.swift */ = {isa = PBXFileReference; lastKnownFileType = sourcecode.swift; path = Sources/QuotaReading.swift; sourceTree = "<group>"; };
		F1000002 /* QuotaRingViews.swift */ = {isa = PBXFileReference; lastKnownFileType = sourcecode.swift; path = Sources/QuotaRingViews.swift; sourceTree = "<group>"; };
		F1000003 /* PanelModel.swift */ = {isa = PBXFileReference; lastKnownFileType = sourcecode.swift; path = Sources/PanelModel.swift; sourceTree = "<group>"; };
		F1000004 /* PanelView.swift */ = {isa = PBXFileReference; lastKnownFileType = sourcecode.swift; path = Sources/PanelView.swift; sourceTree = "<group>"; };
		F1000005 /* App.swift */ = {isa = PBXFileReference; lastKnownFileType = sourcecode.swift; path = Sources/App.swift; sourceTree = "<group>"; };
		F1000006 /* collect.py */ = {isa = PBXFileReference; lastKnownFileType = text.script.python; path = Collectors/collect.py; sourceTree = "<group>"; };
		F1000007 /* LocalQuotaWidget.swift */ = {isa = PBXFileReference; lastKnownFileType = sourcecode.swift; path = Sources/Widget/LocalQuotaWidget.swift; sourceTree = "<group>"; };
		F1000008 /* Widget.entitlements */ = {isa = PBXFileReference; lastKnownFileType = text.plist.entitlements; path = Sources/Widget/Widget.entitlements; sourceTree = "<group>"; };
		F1000009 /* AppInfo.plist */ = {isa = PBXFileReference; lastKnownFileType = text.plist.xml; path = Sources/AppInfo.plist; sourceTree = "<group>"; };
		F1000010 /* LocalQuotaPanel.app */ = {isa = PBXFileReference; explicitFileType = wrapper.application; includeInIndex = 0; path = "本机额度面板.app"; sourceTree = BUILT_PRODUCTS_DIR; };
		F1000011 /* LocalQuotaWidget.appex */ = {isa = PBXFileReference; explicitFileType = "wrapper.app-extension"; includeInIndex = 0; path = LocalQuotaWidget.appex; sourceTree = BUILT_PRODUCTS_DIR; };
		F1000012 /* WidgetKit.framework */ = {isa = PBXFileReference; lastKnownFileType = wrapper.framework; name = WidgetKit.framework; path = System/Library/Frameworks/WidgetKit.framework; sourceTree = SDKROOT; };
		F1000013 /* SwiftUI.framework */ = {isa = PBXFileReference; lastKnownFileType = wrapper.framework; name = SwiftUI.framework; path = System/Library/Frameworks/SwiftUI.framework; sourceTree = SDKROOT; };
		F1000014 /* WidgetInfo.plist */ = {isa = PBXFileReference; lastKnownFileType = text.plist.xml; path = Sources/Widget/WidgetInfo.plist; sourceTree = "<group>"; };
/* End PBXFileReference section */

/* Begin PBXFrameworksBuildPhase section */
		E1000001 /* Frameworks */ = {
			isa = PBXFrameworksBuildPhase;
			buildActionMask = 2147483647;
			files = (
				B1000008 /* WidgetKit.framework in Frameworks */,
				B1000009 /* SwiftUI.framework in Frameworks */,
			);
			runOnlyForDeploymentPostprocessing = 0;
		};
		E2000001 /* Frameworks */ = {
			isa = PBXFrameworksBuildPhase;
			buildActionMask = 2147483647;
			files = (
				B2000004 /* WidgetKit.framework in Frameworks */,
				B2000005 /* SwiftUI.framework in Frameworks */,
			);
			runOnlyForDeploymentPostprocessing = 0;
		};
/* End PBXFrameworksBuildPhase section */

/* Begin PBXGroup section */
		G1000001 = {
			isa = PBXGroup;
			children = (
				F1000001,
				F1000002,
				F1000003,
				F1000004,
				F1000005,
				F1000006,
				F1000007,
				F1000008,
				F1000009,
				F1000014,
				G1000002 /* Products */,
			);
			sourceTree = "<group>";
		};
		G1000002 /* Products */ = {
			isa = PBXGroup;
			children = (
				F1000010,
				F1000011,
			);
			name = Products;
			sourceTree = "<group>";
		};
/* End PBXGroup section */

/* Begin PBXNativeTarget section */
		T1000001 /* LocalQuotaPanel */ = {
			isa = PBXNativeTarget;
			buildConfigurationList = L1000001;
			buildPhases = (
				S1000001 /* Sources */,
				E1000001 /* Frameworks */,
				R1000001 /* Resources */,
				D1000001 /* Embed Foundation Extensions */,
			);
			buildRules = ();
			dependencies = (
				TD100001 /* PBXTargetDependency */,
			);
			name = LocalQuotaPanel;
			productName = "本机额度面板";
			productReference = F1000010;
			productType = "com.apple.product-type.application";
		};
		T2000001 /* LocalQuotaWidget */ = {
			isa = PBXNativeTarget;
			buildConfigurationList = L2000001;
			buildPhases = (
				S2000001 /* Sources */,
				E2000001 /* Frameworks */,
			);
			buildRules = ();
			dependencies = ();
			name = LocalQuotaWidget;
			productName = LocalQuotaWidget;
			productReference = F1000011;
			productType = "com.apple.product-type.app-extension";
		};
/* End PBXNativeTarget section */

/* Begin PBXProject section */
		P1000001 /* Project object */ = {
			isa = PBXProject;
			attributes = {
				BuildIndependentTargetsInParallel = 1;
				LastSwiftUpdateCheck = 1600;
				LastUpgradeCheck = 1600;
			};
			buildConfigurationList = L0000001;
			compatibilityVersion = "Xcode 14.0";
			developmentRegion = zh_CN;
			hasScannedForEncodings = 0;
			knownRegions = (
				zh_CN,
				en,
			);
			mainGroup = G1000001;
			productRefGroup = G1000002 /* Products */;
			projectDirPath = "";
			projectRoot = "";
			targets = (
				T1000001 /* LocalQuotaPanel */,
				T2000001 /* LocalQuotaWidget */,
			);
		};
/* End PBXProject section */

/* Begin PBXResourcesBuildPhase section */
		R1000001 /* Resources */ = {
			isa = PBXResourcesBuildPhase;
			buildActionMask = 2147483647;
			files = (
				B1000006 /* collect.py in Resources */,
			);
			runOnlyForDeploymentPostprocessing = 0;
		};
/* End PBXResourcesBuildPhase section */

/* Begin PBXSourcesBuildPhase section */
		S1000001 /* Sources */ = {
			isa = PBXSourcesBuildPhase;
			buildActionMask = 2147483647;
			files = (
				B1000001,
				B1000002,
				B1000003,
				B1000004,
				B1000005,
			);
			runOnlyForDeploymentPostprocessing = 0;
		};
		S2000001 /* Sources */ = {
			isa = PBXSourcesBuildPhase;
			buildActionMask = 2147483647;
			files = (
				B2000001,
				B2000002,
				B2000003,
			);
			runOnlyForDeploymentPostprocessing = 0;
		};
/* End PBXSourcesBuildPhase section */

/* Begin PBXTargetDependency section */
		TD100001 /* PBXTargetDependency */ = {
			isa = PBXTargetDependency;
			target = T2000001 /* LocalQuotaWidget */;
			targetProxy = C1000001 /* PBXContainerItemProxy */;
		};
/* End PBXTargetDependency section */

/* Begin XCBuildConfiguration section */
		X0000001 /* Release */ = {
			isa = XCBuildConfiguration;
			buildSettings = {
				MACOSX_DEPLOYMENT_TARGET = 14.0;
				SDKROOT = macosx;
				SWIFT_VERSION = 5.0;
				CODE_SIGN_STYLE = Automatic;
				ENABLE_HARDENED_RUNTIME = NO;
			};
			name = Release;
		};
		X1000001 /* Release */ = {
			isa = XCBuildConfiguration;
			buildSettings = {
				INFOPLIST_FILE = Sources/AppInfo.plist;
				PRODUCT_BUNDLE_IDENTIFIER = local.quota.panel;
				PRODUCT_NAME = "本机额度面板";
				EXECUTABLE_NAME = LocalQuotaPanel;
			};
			name = Release;
		};
		X2000001 /* Release */ = {
			isa = XCBuildConfiguration;
			buildSettings = {
				APPLICATION_EXTENSION_API_ONLY = YES;
				CODE_SIGN_ENTITLEMENTS = Sources/Widget/Widget.entitlements;
				INFOPLIST_FILE = Sources/Widget/WidgetInfo.plist;
				PRODUCT_BUNDLE_IDENTIFIER = local.quota.panel.widget;
				PRODUCT_NAME = LocalQuotaWidget;
				SKIP_INSTALL = YES;
			};
			name = Release;
		};
/* End XCBuildConfiguration section */

/* Begin XCConfigurationList section */
		L0000001 = {isa = XCConfigurationList; buildConfigurations = (X0000001); defaultConfigurationIsVisible = 0; defaultConfigurationName = Release; };
		L1000001 = {isa = XCConfigurationList; buildConfigurations = (X1000001); defaultConfigurationIsVisible = 0; defaultConfigurationName = Release; };
		L2000001 = {isa = XCConfigurationList; buildConfigurations = (X2000001); defaultConfigurationIsVisible = 0; defaultConfigurationName = Release; };
/* End XCConfigurationList section */

	};
	rootObject = P1000001 /* Project object */;
}
"""

(PROJ / "project.pbxproj").write_text(PBX, encoding="utf-8")
print(f"Generated {PROJ}")
