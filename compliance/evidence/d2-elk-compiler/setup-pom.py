from pathlib import Path
def deps(a):
    return '\n'.join('<dependency><groupId>%s</groupId><artifactId>%s</artifactId><version>%s</version>%s</dependency>' %
                     (p[0],p[1],p[2],'<classifier>sources</classifier>' if len(p)>3 else '') for p in a)
emf = [('com.genmymodel.emf.gwt',p,'2.12.4') for p in ('emf-common','emf-ecore')]
gwt = [('com.google.gwt',p,'2.9.0') for p in ('gwt-dev','gwt-user')]
xtend = [('org.eclipse.xtend','org.eclipse.xtend.lib','2.20.0'),
         ('org.eclipse.xtext','org.eclipse.xtext.xbase.lib','2.20.0')]
compiler = emf + gwt + xtend + [('com.google.guava','guava','27.1-jre')]
runtime = [('com.google.guava','guava-gwt','27.1-jre')] + gwt + [t+('sources',) for t in emf+xtend] + [
    ('org.eclipse.xtend','org.eclipse.xtend.lib.gwt','2.20.0'),
    ('org.eclipse.xtext','org.eclipse.xtext.xbase.lib.gwt','2.20.0')]
base = '''<project xmlns="http://maven.apache.org/POM/4.0.0">
<modelVersion>4.0.0</modelVersion><groupId>local.mostlytext</groupId>
<artifactId>elk-source-replay</artifactId><version>0.8.2</version>
<properties><project.build.sourceEncoding>UTF-8</project.build.sourceEncoding>
<maven.compiler.source>1.8</maven.compiler.source><maven.compiler.target>1.8</maven.compiler.target></properties>'''
plugins = '''
<build><sourceDirectory>src</sourceDirectory><plugins>
<plugin><groupId>org.eclipse.xtext</groupId><artifactId>xtext-maven-plugin</artifactId><version>2.20.0</version>
<configuration><languages><language><setup>org.eclipse.elk.core.meta.MetaDataStandaloneSetup</setup>
<outputConfigurations><outputConfiguration><outputDirectory>melk</outputDirectory></outputConfiguration></outputConfigurations>
</language></languages></configuration><dependencies>
<dependency><groupId>org.eclipse.elk</groupId><artifactId>org.eclipse.elk.graph</artifactId><version>0.8.1</version></dependency>
<dependency><groupId>org.eclipse.elk</groupId><artifactId>org.eclipse.elk.core.meta</artifactId><version>0.8.1</version></dependency>
</dependencies></plugin>
<plugin><groupId>org.eclipse.xtend</groupId><artifactId>xtend-maven-plugin</artifactId><version>2.20.0</version>
<configuration><outputDirectory>${project.basedir}/xtend-gen</outputDirectory></configuration></plugin>
</plugins></build>'''
Path('work/pom.xml').write_text(base+'<dependencies>'+deps(compiler)+'</dependencies>'+plugins+'</project>')
Path('work/runtime-pom.xml').write_text(base+'<dependencies>'+deps(runtime)+'</dependencies></project>')
