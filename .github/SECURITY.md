# Security Policy

## Reporting a Vulnerability

Please do not report security vulnerabilities in Quiltbit through public GitHub issues. Use GitHub's private vulnerability reporting on the [Quiltbit repository](https://github.com/svbmwjwj/Quiltbit/security/advisories/new) instead.

Include as much of the following as you can:

1. Type of issue
2. Steps to reproduce it
3. Proof-of-concept or exploit code, if available
4. Potential impact, including how an attacker might exploit it

## Scope

This policy covers Quiltbit's own code, mainly the macOS interface and bridge in `src/macos` and the packaging in `dist/mac`. Only the latest release is supported.

Quiltbit is built on the qBittorrent core and libtorrent. If a vulnerability is in that code and also affects qBittorrent itself, please report it to the qBittorrent project as described in [their security policy](https://github.com/qbittorrent/qBittorrent/security/policy) as well.
