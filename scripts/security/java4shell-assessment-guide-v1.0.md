# Java4Shell (CVE-2026-114938) — Vulnerability Assessment Guide

**What it is:** a buffer overflow in the JVM's accelerated Base64 decoder. A malformed Base64 string ending in an extra `=` writes past the output buffer before Java rejects it. Because servers decode Base64 before authentication (Basic auth headers, SAML artifacts, CSRF tokens), the flaw is reachable without a login. The disclosing firm, Calif, demonstrated pre-auth code execution on Jenkins, Jira, Confluence, Keycloak, JFrog Artifactory, and PingFederate under default settings. Scores: 9.2 (Calif, CVSS 4.0), 9.8 preliminary (Red Hat), 8.1 (Oracle). No known exploitation in the wild and no CISA KEV listing as of November 18, 2026.

A host is exposed only when all three checks below come back positive.

## Check 1 — Java version

Affected:

- Java 17: 17.0.6 and later
- Java 21, 25, 27: all builds before the November 2026 fixed releases
- Java SE 8 Performance Pack 8u511b33-perf
- GraalVM for JDK 17.0.21.0.3, 21.0.13.0.3, Enterprise Edition 21.3.20.0.3

Not affected: standard Java 8 and Java 11.

```
java -version
```

Products that bundle their own Java runtime (Jenkins, Jira, and similar) inherit the bundled runtime's version. Check the runtime the service actually runs, not the OS package list alone.

## Check 2 — CPU features

The vulnerable decoder runs only on x86-64 chips with AVX-512 VBMI (Intel Xeon Ice Lake and newer; AMD Zen 4 and newer). ARM64 never runs it.

Run this on the host, and inside any VM or container whose exposure is in question — the JVM acts on the CPU features it can see, and a hypervisor that masks AVX-512 makes the guest safe:

```
grep -m1 '^flags' /proc/cpuinfo | tr ' ' '\n' | grep -E '^(avx512f|avx512bw|avx512vbmi|bmi2)$'
```

All four flags must appear in the output. Any one missing means the vulnerable code path never executes on that system.

## Check 3 — Reachability

The malformed Base64 must reach Java's standard decoder. Common pre-auth paths: HTTP Basic Authorization headers, SAML responses and artifacts, CSRF and session tokens, and any endpoint that Base64-decodes request input before authentication. If the application never decodes attacker-supplied Base64, practical exposure is low even when Checks 1 and 2 are positive.

## Verdict

- All three positive: **exposed**. Patch or apply the stopgap below.
- Check 1 or Check 2 negative: **not exposed** to this CVE.
- Check 3 negative only: exposure unlikely; patch on the normal cycle.

## If exposed

Fixed builds released November 2026: Oracle Java 17.0.21.1, 21.0.13.1, 25.0.5.1, 27.0.1.1; Amazon Corretto 17.0.21.1.2, 21.0.13.1.2, 25.0.5.1.2, 27.0.1.1.4; Azul Zulu 17.70.201, 21.54.201, 25.38.201, 27.30.201. Red Hat had not released fixes for RHEL 8, 9, 10 or its OpenJDK builds as of November 18, 2026. Restart Java services after updating, and rebuild container images so the running process picks up the new build.

Stopgap until patching is possible — start the JVM with:

```
-XX:-UseBASE64Intrinsics
```

This disables only the vulnerable fast decoder and leaves other AVX-512 optimizations in place. Remove the flag once the fixed build is installed. (`-XX:UseAVX=2` also works but disables AVX-512 entirely and prevents JVM startup on ARM64.)

## Detection hints

None of these proves compromise, and their absence does not prove a system is clean:

- Base64 tokens of 32 characters or more ending in `=` whose length is not a multiple of 4, especially in Authorization headers
- Bursts of `IllegalArgumentException` from `java.util.Base64$Decoder`
- Unexplained `hs_err_pid` crash logs or bursts of JVM restarts

Source: The Hacker News, "Java4Shell Flaw (CVE-2026-114938) Enables Pre-Auth RCE in Jira, Jenkins, Keycloak and More," November 2026, and the vendor advisories linked from it (Oracle, OpenJDK, Amazon, Red Hat).
