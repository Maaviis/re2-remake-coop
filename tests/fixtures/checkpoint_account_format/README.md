# Public account-envelope fixtures (E2)

These are public format fixtures, not a player's private save files. Source:
[mi5hmash/AutostrongSharp](https://github.com/mi5hmash/AutostrongSharp/tree/d9956be69ba353bf28b319cfdd31437eef75c525),
commit `d9956be69ba353bf28b319cfdd31437eef75c525`, MIT; see [LICENSE](LICENSE).

* `encrypted.bin.b64`: base64 of upstream `QualityControl.xUnit/Resources/encrypted.bin`,
  Git blob `e17978a5181c8368547b0df6bcabdcc3d0b99f41` (212 bytes decoded).
* `decrypted.bin.b64`: base64 of upstream `QualityControl.xUnit/Resources/decrypted.bin`,
  Git blob `f717e2003ba8c2c6a0c1f8dd21d4fbe4ca87973a` (212 bytes decoded).
* `profile.json`: only the game title, app ID, expanded key and S-box fields
  from upstream `QualityControl.xUnit/Resources/profile.bin`, Git blob
  `fefc185d097eef4dbf7a9b907a8958c5294567da`. The profile's container and blob
  were verified before decoding. Its icon and other metadata are omitted.
* `reference-resigned-1911.b64`: the encrypted public fixture retargeted to
  synthetic account 1911 by the **unmodified upstream C#** `AutoStrongFile`,
  `AutoStrongDataHeader`, `AutoStrongHeader` and `AutoStrongDeencryptor` classes.
  The reference build used the locally installed .NET SDK 9.0.302 and no NuGet
  packages. Its 212 decoded bytes have SHA-256
  `a5a1dacd0c5eb2321e63823eeccbd6aca4a43d756fd2d6323b92726b3b0e7252`.

The Python helper is compared with published plaintext and the separately
compiled C# result. A self-roundtrip alone is insufficient. The helper is an
offline research tool and is not imported or distributed by the game bridge.
These checks prove no native load on another Steam account.
