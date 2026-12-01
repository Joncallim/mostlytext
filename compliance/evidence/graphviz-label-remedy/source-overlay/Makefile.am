## Process this file with automake to produce Makefile.in

AM_CPPFLAGS = \
	-I$(top_srcdir)/lib \
	-I$(top_srcdir)/lib/common \
	-I$(top_srcdir)/lib/cgraph \
	-I$(top_srcdir)/lib/cdt

if WITH_WIN32
AM_CFLAGS = -DGVC_EXPORTS=1
endif

noinst_HEADERS = xlabels.h spatial.h
noinst_LTLIBRARIES = liblabel_C.la

liblabel_C_la_SOURCES = xlabels.c spatial.c
