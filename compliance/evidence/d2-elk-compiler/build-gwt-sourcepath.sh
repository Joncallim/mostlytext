#!/bin/sh
set -eu
scratch="$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)"
jdk="$scratch/amazon-corretto-11.jdk/Contents/Home"
cd "$scratch/work"
mkdir -p classes
cat > "$scratch/offline.sb" <<PROFILE
(version 1)
(allow default)
(deny network*)
(deny file-write*)
(allow file-write* (subpath "$scratch") (subpath "/dev/null"))
PROFILE
find src xtend-gen -name '*.java' | LC_ALL=C sort > java-files.txt
run() {
  /usr/bin/sandbox-exec -f "$scratch/offline.sb" env -i HOME="$scratch/home" PATH=/usr/bin:/bin LC_ALL=en_US.UTF-8 TMPDIR="$scratch/tmp" JAVA_HOME="$jdk" "$@"
}
run "$jdk/bin/javac" "-J-Duser.home=$scratch/home" "-J-Djava.io.tmpdir=$scratch/tmp" -sourcepath src:xtend-gen -encoding UTF-8 -source 8 -target 8 -proc:none -cp "$(cat compile-cp.txt)" -d classes @java-files.txt
run "$jdk/bin/java" -Xmx2G "-Duser.home=$scratch/home" "-Djava.io.tmpdir=$scratch/tmp" -Djava.awt.headless=true -cp "src:xtend-gen:classes:$(cat runtime-cp.txt)" com.google.gwt.dev.Compiler org.eclipse.elk.js.ElkJs -war "$scratch/work/distMinified"
