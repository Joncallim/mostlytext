# Controlled ELK Java and GWT build

This recipe starts with the known ELK 0.8.1 and elkjs 0.8.2 source snapshots. It recompiles the Java sources, generates the MELK/Xtend Java, and directly runs GWT 2.9.0 to emit the stock worker format. Archive identities and both toolchain downloads are recorded in `receipt.json`. The published worker and final D2 source remain separate identities.

## Replay

Use an empty scratch directory on arm64 macOS. The exact tested toolchain is Corretto 11.0.33.1.1 and Maven 3.9.11. Download and verify the four input archives against `receipt.json` before extraction. Extract them into sibling directories named `elk-0.8.1`, `elkjs-0.8.2`, `amazon-corretto-11.jdk` and `apache-maven-3.9.11`. Copy the Python and shell files and `strict-settings.xml` into the scratch directory.

```sh
python3 prepare.py
python3 setup-pom.py
sh run-maven.sh org.eclipse.xtext:xtext-maven-plugin:2.20.0:generate
python3 stage-melk-output.py
sh run-maven.sh org.eclipse.xtend:xtend-maven-plugin:2.20.0:compile
sh run-maven.sh org.apache.maven.plugins:maven-dependency-plugin:3.9.0:build-classpath -Dmdep.outputFile=compile-cp.txt
sh run-maven.sh -f runtime-pom.xml org.apache.maven.plugins:maven-dependency-plugin:3.9.0:build-classpath -Dmdep.outputFile=runtime-cp.txt
sh build-gwt-sourcepath.sh
shasum -a 256 work/distMinified/elk/elk-worker.js
```

The authored Maven recipe permits only Maven Central during dependency acquisition and checks available publisher checksums. Verify the ordered classpaths and pinned jar and POM hashes against the bundled lists before treating another run as equivalent. For an offline Maven replay, populate the recorded cache and pass `--offline` to each Maven invocation. The Java/GWT stage leaves networking disabled and permits writes only in scratch. It runs the toolchain directly and never executes the upstream Gradle or package scripts.

## Scope and result

MELK generation passed and produced 23 Java files. The Xtend compilation added four Java files. The controlled compiler generated `21ae936874db0ba0624b731d7c84a6429d16cfb08253d94fc1cd5daacafbd0a8`, including a repeat run and a run with `-compileReport`. It is the same size as the publisher minified worker, 1,509,333 bytes. Its SHA-256 differs from the publisher's `8b53e63bea3317ac800ec096fcde6c54be28f6025c6f592946749bebb7c434a2`. Shuffling the source roots to match the Gradle classpath layout and trying historical Azul Zulu 11.0.16.1 both yield other nonmatching digests. The fixed split output is one additional candidate, not the archived output. The published minified worker occurs verbatim once at offset 7,977 in the published bundled JavaScript.

The controlled PRETTY build and publisher PRETTY worker have identical sets of 1,908 generated class labels. Their raw JS differs in 85 diff hunks, including synthetic lambda naming/binding/order. The GWT compile report is for the byte-identified controlled output. It is useful to scope conservative notices for Guava, EMF, GWT JRE emulation and Xbase 2.20.0, alongside stock labels and exact source headers. It does not establish code equivalence or exhaust the installed D2 output's attribution. The DataValue and RegEx Java files in the pinned EMF Ecore source archive carry both Eclipse evidence and full embedded Apache 1.1 terms. Include the complete notices even when code for a specific member cannot yet be identified in D2's modified copy.

The initial separate Xtend invocation stopped because its inputs lacked the newly generated CoreOptions class. The next direct javac run hit a toolchain assertion after selecting Java source from dependency jars. Both failures are retained. Adding the generated MELK sources to the Xtend input and bounding javac's source path repaired those issues. As expected with the non-strict upstream entry point, GWT reported 26 ignored units with first-pass errors before successfully compiling and linking one permutation. Further source correspondence, verified source publication, and exact installed D2 verification remain open.

The [embedded ELK receipt](current-embedded-elk.json) preserves the earlier
browser's decoded ELK payload and one occurrence in each native architecture
by matching them to the pinned D2 source. The
[controlled replacement](../d2-elk-replacement/README.md) records the
subsequent browser and native artifacts. [The class-label comparison](minified-class-identities.json)
finds 1,738 identical literal class identities across that source, the first
D2 import and the elkjs minified worker, including fifteen nested classes
from the Apache-1.1 RegEx source. DataValue is identified in the controlled
compile report and its notice is included conservatively.

The controlled worker and the publisher worker produced identical normalized
layout output for a layered chain, a branching tree, a compound layout and
rectangle packing. Run [test-worker-layouts.cjs](test-worker-layouts.cjs) from
the build scratch directory using Node with filesystem read permission limited
to the script, the publisher library and the controlled worker output. This
checks the stock worker API and does not replay D2's synchronous wrapper.
