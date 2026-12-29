# Nautica OS Native security policy

## Reporting a vulnerability

If you have a private channel to the maintainer, use it. Use the subject **Nautica OS Native security report**. Keep the details private while we investigate. Please avoid posting them in issues, discussions or pull requests.

If you need a contact, open an issue titled **Private contact requested** and ask the maintainer to arrange a private conversation. Leave all technical details and personal contact information out of the issue.

Include what you know, even if you cannot reproduce the issue every time.

- The affected component and the version reported by `pacman -Q pacific-native`, or the Git commit for a source build
- The conditions and steps that trigger the issue
- What you expected, what happened and who could be affected
- Any workaround you have already tried

Remove credentials, tokens, personal information and unrelated data from logs and screenshots. If sensitive evidence is essential, describe it in your first message and ask us to arrange a secure transfer.

## Supported versions

| Version | Security updates |
| --- | --- |
| Current Native release in the [package recipe](native/PKGBUILD) | Supported |
| Earlier releases | Best effort |
| Unreleased builds and experimental branches | No guaranteed updates |

We welcome reports about any version. For older builds, we may ask whether the problem also affects the current release.

## What happens next

We aim to acknowledge reports within 72 hours, provide an initial assessment within 7 days and send an update every 14 days while a report remains open. These are response targets. The time needed for a fix depends on the issue.

If we confirm a vulnerability, we will assess its impact, prioritize a fix and coordinate disclosure with you. We will share any available workaround and identify the fixed version when it ships. If we decline a report, we will explain why and review any new evidence you send.
