# ELKJS build wrapper in D2 source packages

The D2 revision 2 and 3 source packages preserve the upstream ELKJS 0.8.2
archive, SHA-256
`b711d4b94005ae4a8deeeec5ccb8e3eab1ef9017991e613ce9a93ccd4453af10`.
The exact embedded Gradle wrapper JAR is 52,271 bytes with SHA-256
`718d7b25ea60b357fc4cb2212ce10b3f03dfd0e6fe5f23f565b15553ec46bb7e`.
Gradle identifies that digest as its [2.5 wrapper JAR](https://gradle.org/release-checksums/).
The JAR's build receipt names Gradle commit
`093765bccd3ee722ed5310583e5ed140688a8c2b`. The wrapper properties separately
select the Gradle 5.4.1 distribution. The properties do not change the
embedded wrapper's version or licence.

The [Gradle 2.5 distribution](https://services.gradle.org/distributions/gradle-2.5-bin.zip)
has SHA-256 `3f953e0cb14bb3f9ebbe11946e84071547bf5dfd575d90cfe9cc4e788da38555`.
Its original LICENSE and NOTICE are the historical supplement inputs:

| Distribution member | SHA-256 |
| --- | --- |
| `gradle-2.5/LICENSE` | `e78d602afd8733b11b42c4d693218c985be28303ebd1a3fbfda0bbaf83b2c56a` |
| `gradle-2.5/NOTICE` | `805f50d5fd73b8e6776e0161274b60d799e50d5ca362e6903c85708460925684` |

The two historical archive digests are
`c2f22100104e68f22560c972872181050d1198d05c7eb59d4c4d31e133dd300c`
(revision 2) and
`dd6651721e6b3337f2d54654d29d8ce983656ff223658e247776042ffc560502`
(revision 3). Preserve those immutable archives and distribute the Gradle
texts alongside them.

The current D2 source package projects the pinned ELKJS archive into the
same source layout, leaving out only the two Gradle wrapper directories,
the JAR, its properties and the two launchers. The [worker build](README.md)
selects ELKJS input under its two Java source trees and invokes the pinned
Java compiler and GWT classpath directly. No Gradle bootstrap executable is
required in the source offer. The ELKJS licence and other archive members
remain present.
