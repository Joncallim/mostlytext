#!/bin/sh
set -eu
scratch="$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)"
jdk="$scratch/amazon-corretto-11.jdk/Contents/Home"
maven="$scratch/apache-maven-3.9.11"
mkdir -p "$scratch/home" "$scratch/tmp"
cd "$scratch/work"
exec env -i HOME="$scratch/home" PATH=/usr/bin:/bin LC_ALL=en_US.UTF-8 TMPDIR="$scratch/tmp" JAVA_HOME="$jdk" \
  "$jdk/bin/java" "-Duser.home=$scratch/home" "-Djava.io.tmpdir=$scratch/tmp" -Djava.awt.headless=true \
  "-Dmaven.home=$maven" "-Dclassworlds.conf=$maven/bin/m2.conf" "-Dmaven.multiModuleProjectDirectory=$scratch/work" \
  -cp "$maven/boot/plexus-classworlds-2.9.0.jar" org.codehaus.plexus.classworlds.launcher.Launcher \
  --batch-mode --strict-checksums --no-transfer-progress -s "$scratch/strict-settings.xml" "-Dmaven.repo.local=$scratch/repository" "$@"
