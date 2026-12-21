#!/bin/sh
# Stamps the built Info.plist with the date of the build:
#   Version (CFBundleShortVersionString) = yyyy.m.d       e.g. 2026.12.11
#   Build   (CFBundleVersion)            = yyyymmdd.HHMM  e.g. 20261211.1530
# Both are period-separated integers, as App Store Connect requires, and they always increase,
# so every build can be uploaded. The time in the build number keeps same-day builds distinct.
#
# Runs as the last Run Script phase of the app and widget targets, after Xcode has written
# the Info.plist and before it signs the bundle. The widget builds first; the app then copies
# the widget's stamp, so the two always match (App Store Connect warns when they differ).

set -eu

PLIST="${TARGET_BUILD_DIR}/${INFOPLIST_PATH}"
WIDGET_PLIST="${BUILT_PRODUCTS_DIR}/ResidencyWidgetExtension.appex/Info.plist"
PLISTBUDDY=/usr/libexec/PlistBuddy

if [ "${PRODUCT_TYPE}" = "com.apple.product-type.application" ] && [ -f "${WIDGET_PLIST}" ]; then
    VERSION=$("${PLISTBUDDY}" -c "Print :CFBundleShortVersionString" "${WIDGET_PLIST}")
    BUILD=$("${PLISTBUDDY}" -c "Print :CFBundleVersion" "${WIDGET_PLIST}")
else
    VERSION=$(date +%Y.%-m.%-d)
    BUILD=$(date +%Y%m%d.%H%M)
fi

"${PLISTBUDDY}" -c "Set :CFBundleShortVersionString ${VERSION}" "${PLIST}"
"${PLISTBUDDY}" -c "Set :CFBundleVersion ${BUILD}" "${PLIST}"
echo "Stamped ${PRODUCT_NAME}: version ${VERSION}, build ${BUILD}"
