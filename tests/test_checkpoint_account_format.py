"""Offline format checks against public fixtures and an independent C# result."""
import base64
from copy import deepcopy
import hashlib
import json
from pathlib import Path
import struct
import unittest
from unittest.mock import patch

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

    def test_conversion_rejects_changes_to_unrelated_header_fields_even_under_optimization(self):
        original_transform = self.cipher.transform

        def wrong_header(header, decrypt):
            if not decrypt:
                header = bytearray(header)
                header[12] ^= 1
            return original_transform(header, decrypt)

        with patch.object(self.cipher, 'transform', side_effect=wrong_header):
            with self.assertRaisesRegex(ValueError, 'account_conversion_mismatch'):
                self.cipher.resign_in_memory(self.encrypted, 1911)


class NativeSaveSetFormatTests(unittest.TestCase):
    """Synthetic three-file sets; these are not native loadable checkpoints."""

    setUp = CheckpointAccountFormatTests.setUp

    def source(self, slot=0):
        selected = 'data000.bin' if slot == 0 else f'data{slot:03d}Slot.bin'
        return {name: bytearray(self.encrypted) for name in
                (selected, 'data021Slot.bin', 'data00-1.bin')}

    @staticmethod
    def hashes(files):
        return {name: hashlib.sha256(raw).hexdigest() for name, raw in files.items()}

    def convert(self, files, *, slot=0, hashes=None, target=1911):
        return self.cipher.resign_save_set_in_memory(
            files, slot=slot, target=target,
            expected_hashes=self.hashes(files) if hashes is None else hashes)

    def test_complete_autosave_and_manual_slot_sets_match_independent_reference(self):
        for slot in (0, 1, 20):
            with self.subTest(slot=slot):
                files = self.source(slot)
                before = deepcopy(files)
                result = self.convert(files, slot=slot)
                self.assertEqual(set(result), set(files))
                self.assertTrue(all(type(raw) is bytes and raw == self.reference for raw in result.values()))
                self.assertEqual(files, before)

    def test_same_owner_returns_independent_immutable_bytes_without_changing_source(self):
        files = self.source()
        _, owner = self.cipher.inspect(self.encrypted)
        result = self.convert(files, target=owner)
        files['data000.bin'][64] ^= 1
        self.assertTrue(all(raw == self.encrypted and type(raw) is bytes for raw in result.values()))

    def test_result_cannot_lose_or_replace_a_file_after_complete_derivation(self):
        result = self.convert(self.source())
        with self.assertRaises(TypeError):
            result['data000.bin'] = self.encrypted
        with self.assertRaises(TypeError):
            del result['data00-1.bin']
        self.assertEqual(set(result), set(self.source()))

    def test_distinct_file_payloads_stay_bound_to_their_own_names_and_roundtrip(self):
        files = self.source()
        expected = {}
        for tag, (name, raw) in enumerate(files.items(), 1):
            raw[64] ^= tag
            struct.pack_into('<I', raw, len(raw)-4, murmur(raw[:-4]))
            golden = bytearray(self.reference)
            golden[64] ^= tag
            struct.pack_into('<I', golden, len(golden)-4, murmur(golden[:-4]))
            expected[name] = bytes(golden)
        before = deepcopy(files)
        derived = self.convert(files)
        self.assertEqual(dict(derived), expected)
        self.assertEqual(len(set(derived.values())), 3)
        for name in files:
            self.assertEqual(derived[name][32:-4], files[name][32:-4])
        _, owner = self.cipher.inspect(self.encrypted)
        restored = self.convert(dict(derived), target=owner)
        self.assertEqual(dict(restored), files)
        self.assertEqual(files, before)

    def test_only_selected_slot_system_and_index_are_accepted(self):
        for change in ('missing_system', 'extra_slot', 'path', 'wrong_slot'):
            files = self.source()
            if change == 'missing_system':
                files.pop('data00-1.bin')
            elif change == 'extra_slot':
                files['data001Slot.bin'] = self.encrypted
            elif change == 'path':
                files['../data000.bin'] = files.pop('data000.bin')
            else:
                files['data001Slot.bin'] = files.pop('data000.bin')
            with self.subTest(change=change), self.assertRaisesRegex(ValueError, 'invalid_save_set_files'):
                self.convert(files)

    def test_a_hash_from_another_source_rejects_each_file_before_derivation(self):
        files = self.source()
        for name in files:
            hashes = self.hashes(files)
            hashes[name] = '0' * 64
            with self.subTest(name=name), self.assertRaisesRegex(ValueError, 'source_hash_mismatch'):
                self.convert(files, hashes=hashes)
        self.assertTrue(all(raw == self.encrypted for raw in files.values()))

    def test_hash_manifest_must_cover_exactly_the_three_source_files(self):
        files = self.source()
        for hashes in ({}, {**self.hashes(files), 'other.bin': '0' * 64},
                       {name: 'A' * 64 for name in files},
                       {name: True for name in files}):
            with self.subTest(hashes=hashes), self.assertRaisesRegex(ValueError, 'invalid_save_set_hashes'):
                self.convert(files, hashes=hashes)

    def test_individually_valid_files_from_different_accounts_cannot_form_one_set(self):
        files = self.source()
        files['data00-1.bin'] = self.reference
        with self.assertRaisesRegex(ValueError, 'inconsistent_source_account'):
            self.convert(files)
        self.assertEqual(files['data00-1.bin'], self.reference)

    def test_matching_sha256_does_not_hide_a_corrupt_native_signature(self):
        files = self.source()
        files['data00-1.bin'][64] ^= 1
        before = deepcopy(files)
        with self.assertRaisesRegex(ValueError, 'invalid_signature'):
            self.convert(files)
        self.assertEqual(files, before)

    def test_slot_and_target_reject_bool_coercion_and_out_of_range_values(self):
        for slot in (True, -1, 21, 0.0, '0'):
            with self.subTest(slot=slot), self.assertRaisesRegex(ValueError, 'invalid_save_set_slot'):
                self.convert(self.source(), slot=slot)
        for target in (True, 0, -1, 2**32, '1911'):
            with self.subTest(target=target), self.assertRaisesRegex(ValueError, 'invalid_target_account'):
                self.convert(self.source(), target=target)

    def test_non_byte_values_and_oversize_sources_are_rejected(self):
        files = self.source()
        for raw in (None, 'not bytes', bytes(32 * 1024 * 1024 + 4)):
            files['data00-1.bin'] = raw
            with self.subTest(kind=type(raw).__name__), self.assertRaisesRegex(ValueError, 'invalid_save_set_bytes'):
                self.convert(files, hashes={name: '0' * 64 for name in files})


if __name__ == '__main__':
    unittest.main()
