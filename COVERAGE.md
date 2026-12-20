# Windows end-to-end tests

Push this suite to a new orphan branch in shivammathur/test-setup-php. The four workflows test the published action on `shivammathur/setup-php@develop`. The recovery jobs check out that same branch to run the packaged entry point and Windows cmdlets directly. Each matrix continues after an individual job fails.

| Workflow | What the tests verify |
| --- | --- |
| [Runtime](.github/workflows/windows.yml) | All 17 PHP series, hosted Windows labels, legacy OpenSSL, version selectors and file precedence, PHP output, architecture, thread safety, symbols, INI templates, CA files, printf, PhpManager, inline PHP, opt-out, patch updates and local configuration |
| [Extensions](.github/workflows/extensions.yml) | Builtins, bundled and external DLLs, PECL pins and stability, custom installers, aliases, disabling, shared dependencies, cache restore, Xdebug 2 and 3, PCOV, JIT and framework example inputs |
| [Tools](.github/workflows/tools.yml) | PHARs, aliases, native binaries, Composer packages, plugins, version selectors, SHA-256 and SHA-512, cache invalidation, Composer auth and settings, offline install, matchers, static analysis, code style, gRPC generation and PHPUnit |
| [Recovery](.github/workflows/recovery.yml) | Direct archive vs PhpManager fallback, rollback with a locked DLL, active CLI INI and extension directory, targeted probes, cached Zend DLLs, prefetched bytes, CA rejection, registry and profile, trace redaction, warnings and hard failures |

The self-hosted tests exercise the self-hosted code paths on disposable GitHub Windows machines. They change the test job's environment, profile, registry and PHP installation. Run them only on disposable hosts. The framework cases verify the Windows setup inputs in the linked examples. They do not provision full applications, external databases or commercial service accounts. Authentication tests use synthetic values and the job's read-only GitHub token.

The suite covers the Windows-specific parts of the README. It exercises PECL through prebuilt Windows DLLs. The Unix development commands `pecl`, `phpize` and `php-config`, source builds, ICU selection and ASAN are outside its scope. Blackfire Player is a negative case on Windows. The two Composer 1 jobs supply pinned package metadata because the public Composer 1 package index has retired.

Version and tool expectations are independent of the action configuration. Review them when the supported series change. The suite requires the external Windows DLLs, PHARs and package repositories that a user installation would reach.
