"""Offline RE2 account-envelope investigation; never imported by the game bridge.

The header cipher is adapted from mi5hmash/AutostrongSharp, commit
d9956be69ba353bf28b319cfdd31437eef75c525. This module only transforms bytes
in memory. It provides no Steam access, file writer, native load or admission.

MIT License

Copyright (c) 2026 Michał Gębicki

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
"""
import base64
import struct

MASK = 0xffffffff


def rot(value, bits):
    return ((value << bits) | (value >> (32-bits))) & MASK


def murmur(data, seed=MASK):
    h = seed
    end = len(data) // 4 * 4
    for (word,) in struct.iter_unpack('<I', data[:end]):
        k = rot(word * 0xcc9e2d51 & MASK, 15) * 0x1b873593 & MASK
        h = (rot(h ^ k, 13) * 5 + 0xe6546b64) & MASK
    tail = int.from_bytes(data[end:], 'little')
    if len(data) != end:
        h ^= rot(tail * 0xcc9e2d51 & MASK, 15) * 0x1b873593 & MASK
    h ^= len(data)
    h = ((h ^ (h >> 16)) * 0x85ebca6b) & MASK
    h = ((h ^ (h >> 13)) * 0xc2b2ae35) & MASK
    return h ^ (h >> 16)


class HeaderCipher:
    def __init__(self, profile):
        if profile.get('AppId') != '883710' or profile.get('GameTitle') != 'Resident Evil 2 Remake':
            raise ValueError('unsupported_re2_profile')
        try:
            self.p = struct.unpack('<18I', base64.b64decode(profile['EncryptionKey'], validate=True))
            self.s = struct.unpack('<1024I', base64.b64decode(profile['Sbox'], validate=True))
        except (KeyError, ValueError, struct.error) as exc:
            raise ValueError('invalid_re2_profile') from exc

    def f(self, value):
        s = self.s
        x = (s[value >> 24] + s[256+((value >> 16) & 255)]) & MASK
        return ((x ^ s[512+((value >> 8) & 255)]) + s[768+(value & 255)]) & MASK

    def transform(self, header, decrypt):
        out = bytearray()
        for a, b in struct.iter_unpack('<II', header):
            if decrypt:
                a ^= self.p[-1]
                for key in self.p[-2:0:-1]:
                    a, b = self.f(a) ^ key ^ b, a
                b ^= self.p[0]
                a, b = b, a
            else:
                a, b = b, a
                b ^= self.p[0]
                for key in self.p[1:-1]:
                    a, b = b, self.f(b) ^ key ^ a
                a ^= self.p[-1]
            out += struct.pack('<II', a, b)
        return bytes(out)

    def inspect(self, raw):
        if len(raw) < 52 or len(raw) % 4 or struct.unpack('<4I', raw[:16]) != (0x53535344, 2, 3, 3):
            raise ValueError('invalid_outer_header')
        if struct.unpack('<I', raw[-4:])[0] != murmur(raw[:-4]):
            raise ValueError('invalid_signature')
        header = self.transform(raw[16:48], True)
        if header[:8] != b'DSSSDSSS':
            raise ValueError('invalid_decrypted_header')
        return header, struct.unpack_from('<I', header, 8)[0]

    def resign_in_memory(self, raw, target):
        if type(target) is not int or not 0 < target <= MASK:
            raise ValueError('invalid_target_account')
        header, owner = self.inspect(raw)
        changed = bytearray(header)
        struct.pack_into('<I', changed, 8, target)
        out = bytearray(raw)
        out[16:48] = self.transform(changed, False)
        struct.pack_into('<I', out, len(out)-4, murmur(out[:-4]))
        decoded, actual = self.inspect(out)
        assert actual == target and decoded[:8] + decoded[12:] == header[:8] + header[12:]
        return bytes(out)
