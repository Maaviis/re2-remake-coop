"""Offline format checks against public fixtures and an independent C# result."""
import base64
from copy import deepcopy
import hashlib
import json
from pathlib import Path
import struct
import unittest

from tools.checkpoint_account_format import HeaderCipher, murmur


FIXTURES = Path(__file__).parent/'fixtures/checkpoint_account_format'


def read_fixture(name):
    return base64.b64decode((FIXTURES/name).read_text(encoding='ascii'))


class CheckpointAccountFormatTests(unittest.TestCase):
    def setUp(self):
        self.profile = json.loads((FIXTURES/'profile.json').read_text(encoding='utf-8'))
        self.cipher = HeaderCipher(self.profile)
        self.encrypted = read_fixture('encrypted.bin.b64')
        self.plain = read_fixture('decrypted.bin.b64')
        self.reference = read_fixture('reference-resigned-1911.b64')

    def test_reference_fixture_provenance(self):
        for raw, expected in ((self.encrypted, 'e17978a5181c8368547b0df6bcabdcc3d0b99f41'),
                              (self.plain, 'f717e2003ba8c2c6a0c1f8dd21d4fbe4ca87973a')):
            self.assertEqual(hashlib.sha1(b'blob '+str(len(raw)).encode()+b'\0'+raw).hexdigest(), expected)
        self.assertEqual(hashlib.sha256(self.reference).hexdigest(),
                         'a5a1dacd0c5eb2321e63823eeccbd6aca4a43d756fd2d6323b92726b3b0e7252')

    def test_murmur_reference_vectors_include_partial_words(self):
        for raw, expected in ((b'', 0), (b'foo', 0xf6a5c420), (b'hello', 0x248bfa47)):
            with self.subTest(raw=raw):
                self.assertEqual(murmur(raw, 0), expected)

    def test_header_matches_published_plaintext_in_both_directions(self):
        header, owner = self.cipher.inspect(self.encrypted)
        self.assertEqual(header, self.plain[16:48])
        self.assertEqual(owner, struct.unpack_from('<I', self.plain, 24)[0])
        self.assertEqual(self.cipher.transform(self.plain[16:48], False), self.encrypted[16:48])

    def test_same_account_preserves_every_byte(self):
        _, owner = self.cipher.inspect(self.encrypted)
        self.assertEqual(self.cipher.resign_in_memory(self.encrypted, owner), self.encrypted)

    def test_changed_account_matches_independent_upstream_csharp_result(self):
        self.assertEqual(self.cipher.resign_in_memory(self.encrypted, 1911), self.reference)
        _, owner = self.cipher.inspect(self.reference)
        self.assertEqual(owner, 1911)

    def test_account_roundtrip_preserves_payload_and_source_buffer(self):
        original = bytearray(self.encrypted)
        _, owner = self.cipher.inspect(original)
        changed = self.cipher.resign_in_memory(original, 1911)
        self.assertEqual(original, self.encrypted)
        self.assertEqual(self.cipher.resign_in_memory(changed, owner), self.encrypted)
        self.assertNotEqual(changed, original)
        self.assertEqual(changed[:24], original[:24])
        self.assertEqual(changed[32:-4], original[32:-4])

    def test_corrupt_payload_or_signature_is_never_resigned(self):
        for at in (64, len(self.encrypted)-1):
            damaged = bytearray(self.encrypted)
            damaged[at] ^= 1
            with self.subTest(at=at), self.assertRaisesRegex(ValueError, 'invalid_signature'):
                self.cipher.resign_in_memory(damaged, 1911)

    def test_unsupported_or_incomplete_outer_header_is_rejected(self):
        wrong = bytearray(self.encrypted)
        struct.pack_into('<I', wrong, 8, 4)
        for raw in (b'', self.encrypted[:51], self.encrypted[:-1], wrong):
            with self.subTest(size=len(raw)), self.assertRaisesRegex(ValueError, 'invalid_outer_header'):
                self.cipher.inspect(raw)

    def test_account_must_be_a_positive_uint32_not_a_coercible_value(self):
        for target in (0, -1, 2**32, True, 1.0, '1911'):
            with self.subTest(target=target), self.assertRaisesRegex(ValueError, 'invalid_target_account'):
                self.cipher.resign_in_memory(self.encrypted, target)

    def test_wrong_game_and_incomplete_profile_are_rejected(self):
        wrong = {**self.profile, 'AppId': '1'}
        with self.assertRaisesRegex(ValueError, 'unsupported_re2_profile'):
            HeaderCipher(wrong)
        for key in ('EncryptionKey', 'Sbox'):
            wrong = deepcopy(self.profile)
            wrong[key] = 'AAAA'
            with self.subTest(key=key), self.assertRaisesRegex(ValueError, 'invalid_re2_profile'):
                HeaderCipher(wrong)

    def test_incorrect_valid_size_key_cannot_claim_a_decrypted_header(self):
        wrong = {**self.profile, 'EncryptionKey': base64.b64encode(bytes(72)).decode()}
        with self.assertRaisesRegex(ValueError, 'invalid_decrypted_header'):
            HeaderCipher(wrong).inspect(self.encrypted)


if __name__ == '__main__':
    unittest.main()
