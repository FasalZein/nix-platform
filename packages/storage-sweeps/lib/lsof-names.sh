# shellcheck shell=bash
# lsof-names.sh: read the names that lsof prints. Source it; one function.
#
# lsof_names: a filter for `LC_ALL=C lsof -F...` output. It decodes the names
# (lines that start with n) and passes every other line on. Under LC_ALL=C lsof
# prints a backslash as two and each byte of a non-ASCII letter as \xNN; both
# are undone here. A UTF-8 locale instead is not enough: lsof still escapes the
# characters that locale does not know (new emoji). \n, \t and the like stand
# for control characters and stay as they are: a caller must count a path with a
# control character as in use. Any other escape becomes the byte 001: a name
# that cannot be read. Fails when perl fails: a failed snapshot, not an empty one.
# PERL_UNICODE and PERL5OPT of the caller are switched off: with -C in one of
# them perl writes each decoded byte as a letter of two, and no path matches.
lsof_names() {
  # shellcheck disable=SC2016 # perl code
  LC_ALL=C PERL_UNICODE=0 PERL5OPT='' /usr/bin/perl -pe 'next unless /^n/;
    s{\\(x[0-9a-f]{2}|.)}{ my $e = $1;
      $e eq "\\" ? $e : $e =~ /^[bfnrt]$/ ? "\\$e" : $e =~ /^x([89a-f].)$/ ? chr hex $1 : "\001" }ge'
}
