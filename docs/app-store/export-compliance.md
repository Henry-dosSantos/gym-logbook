# Export compliance

## Answer

**The app does not use encryption.**

If a questionnaire still appears on the build:

| Question | Answer |
| --- | --- |
| Does your app use encryption? / Is your app designed to use cryptography, or does it contain or incorporate cryptography? | **No** |
| Upload documentation (CCATS, French encryption declaration) | Do not upload anything. None is required. |

`ITSAppUsesNonExemptEncryption` is already `NO` in `ios/Dossier/project.yml`, so App Store Connect should skip the question on each upload. The key means the app uses no encryption, or only encryption that is exempt. Both descriptions fit. The accurate one is that the app uses none.

## Why that answer is right

Checked in the iPhone target:

- No CryptoKit, CommonCrypto, or Security framework calls
- No keychain
- No HTTPS client and no `URLSession`. The app never opens a connection, so it does not use TLS
- The log and settings are plaintext UTF-8 and JSON on disk
- The app does not set a file-protection class and does not implement an encryption algorithm

iOS encrypts the device at rest for every app. That is the operating system, not cryptography this app implements, and it is not something you declare as app encryption.

The web app is not in the binary. It is not part of this upload's encryption answers.

## If you add network later

Calling Apple's HTTPS stack is exempt encryption: you would answer **Yes**, then qualify for the exemption "encryption limited to that within the Apple operating system," and you would keep `ITSAppUsesNonExemptEncryption` set to `NO`. You would still not upload a French form or a CCATS unless you add your own algorithm. Update this file in the same change.
