#!/usr/bin/env bash
# QML tests: every tests/qml/tst_*.qml through qmltestrunner, offscreen.
# qmltestrunner exits with the number of failures; its "Totals:" line stays
# in the output for tests/run.sh. Reading a fixture is a local XHR, which Qt
# allows only with QML_XHR_ALLOW_FILE_READ.
cd "$(dirname "$0")/../.." || exit 2
QML_XHR_ALLOW_FILE_READ=1 QT_QPA_PLATFORM=offscreen exec /usr/lib/qt6/bin/qmltestrunner -input tests/qml -import contents/ui "$@"
