-- upstream: https://github.com/SafeteeWoW/LibDeflate/blob/afc3b78d12fb3bcfa6b21e5332031ad3d7572e19/LibDeflate.lua

local MinHeap = require('./internals/MinHeap')
local StoreBlock = require('./internals/StoreBlock')
local createDictionary = require('./createDictionary')
local getBlockLZ77Result = require('./internals/getBlockLZ77Result')
local isEqualAdler32 = require('./isEqualAdler32')
local isValidArguments = require('./internals/isValidArguments')
local loadStringToTable = require('./internals/loadStringToTable')

local minHeapPush = MinHeap.push
local minHeapPop = MinHeap.pop

local getStoreBlockSize = StoreBlock.getStoreBlockSize
local compressStoreBlock = StoreBlock.compressStoreBlock

export type Dictionary = createDictionary.Dictionary

--[[--
LibDeflate 1.0.2-release <br>
Pure Lua compressor and decompressor with high compression ratio using
DEFLATE/zlib format.

@file LibDeflate.lua
@author Haoqian He (Github: SafeteeWoW; World of Warcraft: Safetyy-Illidan(US))
@copyright LibDeflate <2018-2021> Haoqian He
@license zlib License

This library is implemented according to the following specifications. <br>
Report a bug if LibDeflate is not fully compliant with those specs. <br>
Both compressors and decompressors have been implemented in the library.<br>
1. RFC1950: DEFLATE Compressed Data Format Specification version 1.3 <br>
https://tools.ietf.org/html/rfc1951 <br>
2. RFC1951: ZLIB Compressed Data Format Specification version 3.3 <br>
https://tools.ietf.org/html/rfc1950 <br>

This library requires Lua 5.1/5.2/5.3/5.4 interpreter or LuaJIT v2.0+. <br>
This library does not have any dependencies. <br>
<br>
This file "LibDeflate.lua" is the only source file of
the library. <br>
Submit suggestions or report bugs to
https://github.com/safeteeWow/LibDeflate/issues
]]

--[[
zlib License

(C) 2018-2021 Haoqian He

This software is provided 'as-is', without any express or implied
warranty.  In no event will the authors be held liable for any damages
arising from the use of this software.

Permission is granted to anyone to use this software for any purpose,
including commercial applications, and to alter it and redistribute it
freely, subject to the following restrictions:

1. The origin of this software must not be misrepresented; you must not
   claim that you wrote the original software. If you use this software
   in a product, an acknowledgment in the product documentation would be
   appreciated but is not required.
2. Altered source versions must be plainly marked as such, and must not be
   misrepresented as being the original software.
3. This notice may not be removed or altered from any source distribution.

License History:
1. GNU General Public License Version 3 in v1.0.0 and earlier versions.
2. GNU Lesser General Public License Version 3 in v1.0.1
3. the zlib License since v1.0.2

Credits and Disclaimer:
This library rewrites the code from the algorithm
and the ideas of the following projects,
and uses their code to help to test the correctness of this library,
but their code is not included directly in the library itself.
Their original licenses shall be comply when used.

1. zlib, by Jean-loup Gailly (compression) and Mark Adler (decompression).
	http://www.zlib.net/
	Licensed under zlib License. http://www.zlib.net/zlib_license.html
	For the compression algorithm.
2. puff, by Mark Adler. https://github.com/madler/zlib/tree/master/contrib/puff
	Licensed under zlib License. http://www.zlib.net/zlib_license.html
	For the decompression algorithm.
3. LibCompress, by jjsheets and Galmok of European Stormrage (Horde)
	https://www.wowace.com/projects/libcompress
	Licensed under GPLv2.
	https://www.gnu.org/licenses/old-licenses/gpl-2.0.html
	For the code to create customized codec.
4. WeakAuras2,
	https://github.com/WeakAuras/WeakAuras2
	Licensed under GPLv2.
	For the 6bit encoding and decoding.
]]
--[[
	Curseforge auto-packaging replacements:

	Project Date: @project-date-iso@
	Project Hash: @project-hash@
	Project Version: @project-version@
--]]
local LibDeflate = {
    createDictionary = createDictionary,
}

-- localize Lua api for faster access.
local string_byte = string.byte
local string_char = string.char
local string_sub = string.sub
local table_concat = table.concat
local table_sort = table.sort

-- Converts i to 2^i, (0<=i<=32)
-- This is used to implement bit left shift and bit right shift.
-- "x >> y" in C:   "(x-x%_pow2[y])/_pow2[y]" in Lua
-- "x << y" in C:   "x*_pow2[y]" in Lua
local _pow2: { [number]: number } = {}

-- Converts any byte to a character, (0<=byte<=255)
local _byte_to_char = {}

-- _reverseBitsTbl[len][val] stores the bit reverse of
-- the number with bit length "len" and value "val"
-- For example, decimal number 6 with bits length 5 is binary 00110
-- It's reverse is binary 01100,
-- which is decimal 12 and 12 == _reverseBitsTbl[5][6]
-- 1<=len<=9, 0<=val<=2^len-1
-- The reason for 1<=len<=9 is that the max of min bitlen of huffman code
-- of a huffman alphabet is 9?
local _reverse_bits_tbl = {}

-- Convert a literal/LZ77_length deflate code to LZ77 base length
-- The key of the table is (code - 256), 257<=code<=285
local _literal_deflate_code_to_base_len = {
    3,
    4,
    5,
    6,
    7,
    8,
    9,
    10,
    11,
    13,
    15,
    17,
    19,
    23,
    27,
    31,
    35,
    43,
    51,
    59,
    67,
    83,
    99,
    115,
    131,
    163,
    195,
    227,
    258,
}

-- Convert a literal/LZ77_length deflate code to base LZ77 length extra bits
-- The key of the table is (code - 256), 257<=code<=285
local _literal_deflate_code_to_extra_bitlen = {
    0,
    0,
    0,
    0,
    0,
    0,
    0,
    0,
    1,
    1,
    1,
    1,
    2,
    2,
    2,
    2,
    3,
    3,
    3,
    3,
    4,
    4,
    4,
    4,
    5,
    5,
    5,
    5,
    0,
}

-- Convert a distance deflate code to base LZ77 distance. (0<=code<=29)
-- selene: allow(mixed_table)
local _dist_deflate_code_to_base_dist = {
    [0] = 1,
    2,
    3,
    4,
    5,
    7,
    9,
    13,
    17,
    25,
    33,
    49,
    65,
    97,
    129,
    193,
    257,
    385,
    513,
    769,
    1025,
    1537,
    2049,
    3073,
    4097,
    6145,
    8193,
    12289,
    16385,
    24577,
}

-- Convert a distance deflate code to LZ77 bits length. (0<=code<=29)
-- selene: allow(mixed_table)
local _dist_deflate_code_to_extra_bitlen = {
    [0] = 0,
    0,
    0,
    0,
    1,
    1,
    2,
    2,
    3,
    3,
    4,
    4,
    5,
    5,
    6,
    6,
    7,
    7,
    8,
    8,
    9,
    9,
    10,
    10,
    11,
    11,
    12,
    12,
    13,
    13,
}

-- The code order of the first huffman header in the dynamic deflate block.
-- See the page 12 of RFC1951
local _rle_codes_huffman_bitlen_order = {
    16,
    17,
    18,
    0,
    8,
    7,
    9,
    6,
    10,
    5,
    11,
    4,
    12,
    3,
    13,
    2,
    14,
    1,
    15,
}

-- The following tables are used by fixed deflate block.
-- The value of these tables are assigned at the bottom of the source.

-- The huffman code of the literal/LZ77_length deflate codes,
-- in fixed deflate block.
local _fix_block_literal_huffman_code

-- Convert huffman code of the literal/LZ77_length to deflate codes,
-- in fixed deflate block.
local _fix_block_literal_huffman_to_deflate_code

-- The bit length of the huffman code of literal/LZ77_length deflate codes,
-- in fixed deflate block.
local _fix_block_literal_huffman_bitlen

-- The count of each bit length of the literal/LZ77_length deflate codes,
-- in fixed deflate block.
local _fix_block_literal_huffman_bitlen_count

-- The huffman code of the distance deflate codes,
-- in fixed deflate block.
local _fix_block_dist_huffman_code

-- Convert huffman code of the distance to deflate codes,
-- in fixed deflate block.
local _fix_block_dist_huffman_to_deflate_code

-- The bit length of the huffman code of the distance deflate codes,
-- in fixed deflate block.
local _fix_block_dist_huffman_bitlen

-- The count of each bit length of the huffman code of
-- the distance deflate codes,
-- in fixed deflate block.
local _fix_block_dist_huffman_bitlen_count

for i = 0, 255 do
    _byte_to_char[i] = string_char(i)
end

do
    local pow = 1
    for i = 0, 32 do
        _pow2[i] = pow
        pow = pow * 2
    end
end

for i = 1, 9 do
    _reverse_bits_tbl[i] = {}
    for j = 0, _pow2[i + 1] - 1 do
        local reverse = 0
        local value = j
        for _ = 1, i do
            -- The following line is equivalent to "res | (code %2)" in C.
            reverse = reverse - reverse % 2 + (((reverse % 2 == 1) or (value % 2) == 1) and 1 or 0)
            value = (value - value % 2) / 2
            reverse = reverse * 2
        end
        _reverse_bits_tbl[i][j] = (reverse - reverse % 2) / 2
    end
end

--- Calculate the Adler-32 checksum of the string. <br>
-- See RFC1950 Page 9 https://tools.ietf.org/html/rfc1950 for the
-- definition of Adler-32 checksum.
-- @param str [string] the input string to calcuate its Adler-32 checksum.
-- @return [integer] The Adler-32 checksum, which is greater or equal to 0,
-- and less than 2^32 (4294967296).
function LibDeflate.adler32(str)
    -- This function is loop unrolled by better performance.
    --
    -- Here is the minimum code:
    --
    -- local a = 1
    -- local b = 0
    -- for i=1, #str do
    -- 		local s = string.byte(str, i, i)
    -- 		a = (a+s)%65521
    -- 		b = (b+a)%65521
    -- 		end
    -- return b*65536+a
    if type(str) ~= 'string' then
        error(`Usage: LibDeflate.adler32(str): 'str' - string expected got 'type(str)'.`, 2)
    end
    local strlen = #str

    local i = 1
    local a = 1
    local b = 0
    while i <= strlen - 15 do
        local x1, x2, x3, x4, x5, x6, x7, x8, x9, x10, x11, x12, x13, x14, x15, x16 =
            string_byte(str, i, i + 15)
        b = (
            b
            + 16 * a
            + 16 * x1
            + 15 * x2
            + 14 * x3
            + 13 * x4
            + 12 * x5
            + 11 * x6
            + 10 * x7
            + 9 * x8
            + 8 * x9
            + 7 * x10
            + 6 * x11
            + 5 * x12
            + 4 * x13
            + 3 * x14
            + 2 * x15
            + x16
        ) % 65521
        a = (
            a
            + x1
            + x2
            + x3
            + x4
            + x5
            + x6
            + x7
            + x8
            + x9
            + x10
            + x11
            + x12
            + x13
            + x14
            + x15
            + x16
        ) % 65521
        i = i + 16
    end
    while i <= strlen do
        local x = string_byte(str, i, i)
        a = (a + x) % 65521
        b = (b + a) % 65521
        i = i + 1
    end
    return (b * 65536 + a) % 4294967296
end

--[[ --------------------------------------------------------------------------
      Compress code
  --]]
--------------------------------------------------------------------------

-- partial flush to save memory
local _FLUSH_MODE_MEMORY_CLEANUP = 0
-- full flush with partial bytes
local _FLUSH_MODE_OUTPUT = 1
-- write bytes to get to byte boundary
local _FLUSH_MODE_BYTE_BOUNDARY = 2
-- no flush, just get num of bits written so far
local _FLUSH_MODE_NO_FLUSH = 3

--[[
      Create an empty writer to easily write stuffs as the unit of bits.
      Return values:
      1. WriteBits(code, bitlen):
      2. WriteString(str):
      3. Flush(mode):
  --]]
local function createWriter()
    local buffer_size = 0
    local cache = 0
    local cache_bitlen = 0
    local total_bitlen = 0
    local buffer = {}
    -- When buffer is big enough, flush into result_buffer to save memory.
    local result_buffer = {}

    -- Write bits with value "value" and bit length of "bitlen" into writer.
    -- @param value: The value being written
    -- @param bitlen: The bit length of "value"
    -- @return nil
    local function writeBits(value: number, bitlen: number)
        cache = cache + value * _pow2[cache_bitlen]
        cache_bitlen = cache_bitlen + bitlen
        total_bitlen = total_bitlen + bitlen
        -- Only bulk to buffer every 4 bytes. This is quicker.
        if cache_bitlen >= 32 then
            buffer_size = buffer_size + 1
            buffer[buffer_size] = _byte_to_char[cache % 256]
                .. _byte_to_char[((cache - cache % 256) / 256 % 256)]
                .. _byte_to_char[((cache - cache % 65536) / 65536 % 256)]
                .. _byte_to_char[((cache - cache % 16777216) / 16777216 % 256)]
            local rshift_mask = _pow2[32 - cache_bitlen + bitlen]
            cache = (value - value % rshift_mask) / rshift_mask
            cache_bitlen = cache_bitlen - 32
        end
    end

    -- Write the entire string into the writer.
    -- @param str The string being written
    -- @return nil
    local function writeString(str: string)
        for _ = 1, cache_bitlen, 8 do
            buffer_size = buffer_size + 1
            buffer[buffer_size] = string_char(cache % 256)
            cache = (cache - cache % 256) / 256
        end
        cache_bitlen = 0
        buffer_size = buffer_size + 1
        buffer[buffer_size] = str
        total_bitlen = total_bitlen + #str * 8
    end

    -- Flush current stuffs in the writer and return it.
    -- This operation will free most of the memory.
    -- @param mode See the descrtion of the constant and the source code.
    -- @return The total number of bits stored in the writer right now.
    -- for byte boundary mode, it includes the padding bits.
    -- for output mode, it does not include padding bits.
    -- @return Return the outputs if mode is output.
    local function flushWriter(mode: number): (number, string?)
        if mode == _FLUSH_MODE_NO_FLUSH then
            return total_bitlen
        end

        if mode == _FLUSH_MODE_OUTPUT or mode == _FLUSH_MODE_BYTE_BOUNDARY then
            -- Full flush, also output cache.
            -- Need to pad some bits if cache_bitlen is not multiple of 8.
            local padding_bitlen = (8 - cache_bitlen % 8) % 8

            if cache_bitlen > 0 then
                -- padding with all 1 bits, mainly because "\000" is not
                -- good to be tranmitted. I do this so "\000" is a little bit
                -- less frequent.
                cache = cache - _pow2[cache_bitlen] + _pow2[cache_bitlen + padding_bitlen]
                for _ = 1, cache_bitlen, 8 do
                    buffer_size = buffer_size + 1
                    buffer[buffer_size] = _byte_to_char[cache % 256]
                    cache = (cache - cache % 256) / 256
                end

                cache = 0
                cache_bitlen = 0
            end
            if mode == _FLUSH_MODE_BYTE_BOUNDARY then
                total_bitlen = total_bitlen + padding_bitlen
                return total_bitlen
            end
        end

        local flushed = table_concat(buffer)
        buffer = {}
        buffer_size = 0
        result_buffer[#result_buffer + 1] = flushed

        if mode == _FLUSH_MODE_MEMORY_CLEANUP then
            return total_bitlen
        else
            return total_bitlen, table_concat(result_buffer)
        end
    end

    return writeBits, writeString, flushWriter
end

-- Deflate defines a special huffman tree, which is unique once the bit length
-- of huffman code of all symbols are known.
-- @param bitlen_count Number of symbols with a specific bitlen
-- @param symbol_bitlen The bit length of a symbol
-- @param max_symbol The max symbol among all symbols,
--		which is (number of symbols - 1)
-- @param max_bitlen The max huffman bit length among all symbols.
-- @return The huffman code of all symbols.
local function getHuffmanCodeFromBitlen(
    bitlen_counts: { number },
    symbol_bitlens: { number },
    max_symbol: number,
    max_bitlen: number
)
    local huffman_code = 0
    local next_codes = {}
    local symbol_huffman_codes = {}
    for bitlen = 1, max_bitlen do
        huffman_code = (huffman_code + (bitlen_counts[bitlen - 1] or 0)) * 2
        next_codes[bitlen] = huffman_code
    end
    for symbol = 0, max_symbol do
        local bitlen = symbol_bitlens[symbol]
        if bitlen then
            huffman_code = next_codes[bitlen]
            next_codes[bitlen] = huffman_code + 1

            -- Reverse the bits of huffman code,
            -- because most signifant bits of huffman code
            -- is stored first into the compressed data.
            -- @see RFC1951 Page5 Section 3.1.1
            if bitlen <= 9 then -- Have cached reverse for small bitlen.
                symbol_huffman_codes[symbol] = _reverse_bits_tbl[bitlen][huffman_code]
            else
                local reverse = 0
                for _ = 1, bitlen do
                    reverse = reverse
                        - reverse % 2
                        + (((reverse % 2 == 1) or (huffman_code % 2) == 1) and 1 or 0)
                    huffman_code = (huffman_code - huffman_code % 2) / 2
                    reverse = reverse * 2
                end
                symbol_huffman_codes[symbol] = (reverse - reverse % 2) / 2
            end
        end
    end
    return symbol_huffman_codes
end

-- A helper function to sort heap elements
-- a[1], b[1] is the huffman frequency
-- a[2], b[2] is the symbol value.
local function sortByFirstThenSecond(a: { number }, b: { number }): boolean
    return a[1] < b[1] or (a[1] == b[1] and a[2] < b[2])
end

-- Calculate the huffman bit length and huffman code.
-- @param symbol_count: A table whose table key is the symbol, and table value
--		is the symbol frenquency (nil means 0 frequency).
-- @param max_bitlen: See description of return value.
-- @param max_symbol: The maximum symbol
-- @return a table whose key is the symbol, and the value is the huffman bit
--		bit length. We guarantee that all bit length <= max_bitlen.
--		For 0<=symbol<=max_symbol, table value could be nil if the frequency
--		of the symbol is 0 or nil.
-- @return a table whose key is the symbol, and the value is the huffman code.
-- @return a number indicating the maximum symbol whose bitlen is not 0.
local function getHuffmanBitlenAndCode(symbol_counts, max_bitlen: number, max_symbol)
    local heap_size
    local max_non_zero_bitlen_symbol = -1
    local leafs = {}
    local heap = {}
    local symbol_bitlens = {}
    local symbol_codes = {}
    local bitlen_counts = {}

    --[[
          tree[1]: weight, temporarily used as parent and bitLengths
          tree[2]: symbol
          tree[3]: left child
          tree[4]: right child
      --]]
    local number_unique_symbols = 0
    for symbol, count in pairs(symbol_counts) do
        number_unique_symbols = number_unique_symbols + 1
        leafs[number_unique_symbols] = { count, symbol }
    end

    if number_unique_symbols == 0 then
        -- no code.
        return {}, {}, -1
    elseif number_unique_symbols == 1 then
        -- Only one code. In this case, its huffman code
        -- needs to be assigned as 0, and bit length is 1.
        -- This is the only case that the return result
        -- represents an imcomplete huffman tree.
        local symbol = leafs[1][2]
        symbol_bitlens[symbol] = 1
        symbol_codes[symbol] = 0
        return symbol_bitlens, symbol_codes, symbol
    else
        table_sort(leafs, sortByFirstThenSecond)
        heap_size = number_unique_symbols
        for i = 1, heap_size do
            heap[i] = leafs[i]
        end

        while heap_size > 1 do
            -- Note: pop does not change table size of heap
            local leftChild = minHeapPop(heap, heap_size)
            heap_size = heap_size - 1
            local rightChild = minHeapPop(heap, heap_size)
            heap_size = heap_size - 1
            local newNode: { number | { number } } =
                { leftChild[1] + rightChild[1], -1, leftChild, rightChild }
            minHeapPush(heap, newNode :: any, heap_size)
            heap_size = heap_size + 1
        end

        -- Number of leafs whose bit length is greater than max_len.
        local number_bitlen_overflow = 0

        -- Calculate bit length of all nodes
        local fifo: { number | { number } } = { heap[1], 0, 0, 0 } -- preallocate some spaces.
        local fifo_size = 1
        local index = 1
        heap[1][1] = 0
        while index <= fifo_size do -- Breath first search
            -- deviation: use any to satisfy type checker
            local e: any = fifo[index]
            local bitlen = e[1]
            local symbol = e[2]
            local left_child = e[3]
            local right_child = e[4]
            if left_child then
                fifo_size = fifo_size + 1
                fifo[fifo_size] = left_child
                left_child[1] = bitlen + 1
            end
            if right_child then
                fifo_size = fifo_size + 1
                fifo[fifo_size] = right_child
                right_child[1] = bitlen + 1
            end
            index = index + 1

            if bitlen > max_bitlen then
                number_bitlen_overflow = number_bitlen_overflow + 1
                bitlen = max_bitlen
            end
            if symbol >= 0 then
                symbol_bitlens[symbol] = bitlen
                max_non_zero_bitlen_symbol = (symbol > max_non_zero_bitlen_symbol) and symbol
                    or max_non_zero_bitlen_symbol
                bitlen_counts[bitlen] = (bitlen_counts[bitlen] or 0) + 1
            end
        end

        -- Resolve bit length overflow
        -- @see ZLib/trees.c:gen_bitlen(s, desc), for reference
        if number_bitlen_overflow > 0 then
            repeat
                local bitlen = max_bitlen - 1
                while (bitlen_counts[bitlen] or 0) == 0 do
                    bitlen = bitlen - 1
                end
                -- move one leaf down the tree
                bitlen_counts[bitlen] = bitlen_counts[bitlen] - 1
                -- move one overflow item as its brother
                bitlen_counts[bitlen + 1] = (bitlen_counts[bitlen + 1] or 0) + 2
                bitlen_counts[max_bitlen] = bitlen_counts[max_bitlen] - 1
                number_bitlen_overflow = number_bitlen_overflow - 2
            until number_bitlen_overflow <= 0

            index = 1
            for bitlen = max_bitlen, 1, -1 do
                local n = bitlen_counts[bitlen] or 0
                while n > 0 do
                    local symbol = leafs[index][2]
                    symbol_bitlens[symbol] = bitlen
                    n = n - 1
                    index = index + 1
                end
            end
        end

        symbol_codes =
            getHuffmanCodeFromBitlen(bitlen_counts, symbol_bitlens, max_symbol, max_bitlen)
        return symbol_bitlens, symbol_codes, max_non_zero_bitlen_symbol
    end
end

-- Calculate the first huffman header in the dynamic huffman block
-- @see RFC1951 Page 12
-- @param lcode_bitlen: The huffman bit length of literal/LZ77_length.
-- @param max_non_zero_bitlen_lcode: The maximum literal/LZ77_length symbol
--		whose huffman bit length is not zero.
-- @param dcode_bitlen: The huffman bit length of LZ77 distance.
-- @param max_non_zero_bitlen_dcode: The maximum LZ77 distance symbol
--		whose huffman bit length is not zero.
-- @return The run length encoded codes.
-- @return The extra bits. One entry for each rle code that needs extra bits.
--		(code == 16 or 17 or 18).
-- @return The count of appearance of each rle codes.
local function runLengthEncodeHuffmanBitlen(
    lcode_bitlens: { number },
    max_non_zero_bitlen_lcode: number,
    dcode_bitlens: { number },
    max_non_zero_bitlen_dcode: number
)
    local rle_code_tblsize = 0
    local rle_codes = {}
    local rle_code_counts = {}
    local rle_extra_bits_tblsize = 0
    local rle_extra_bits = {}
    local prev = nil
    local count = 0

    -- If there is no distance code, assume one distance code of bit length 0.
    -- RFC1951: One distance code of zero bits means that
    -- there are no distance codes used at all (the data is all literals).
    max_non_zero_bitlen_dcode = (max_non_zero_bitlen_dcode < 0) and 0 or max_non_zero_bitlen_dcode
    local max_code = max_non_zero_bitlen_lcode + max_non_zero_bitlen_dcode + 1

    for code = 0, max_code + 1 do
        local len = (code <= max_non_zero_bitlen_lcode) and (lcode_bitlens[code] or 0)
            or (
                (code <= max_code)
                    and (dcode_bitlens[code - max_non_zero_bitlen_lcode - 1] or 0)
                or nil
            )
        if len == prev then
            count = count + 1
            if len ~= 0 and count == 6 then
                rle_code_tblsize = rle_code_tblsize + 1
                rle_codes[rle_code_tblsize] = 16
                rle_extra_bits_tblsize = rle_extra_bits_tblsize + 1
                rle_extra_bits[rle_extra_bits_tblsize] = 3
                rle_code_counts[16] = (rle_code_counts[16] or 0) + 1
                count = 0
            elseif len == 0 and count == 138 then
                rle_code_tblsize = rle_code_tblsize + 1
                rle_codes[rle_code_tblsize] = 18
                rle_extra_bits_tblsize = rle_extra_bits_tblsize + 1
                rle_extra_bits[rle_extra_bits_tblsize] = 127
                rle_code_counts[18] = (rle_code_counts[18] or 0) + 1
                count = 0
            end
        else
            if count == 1 then
                rle_code_tblsize = rle_code_tblsize + 1
                rle_codes[rle_code_tblsize] = prev
                rle_code_counts[prev] = (rle_code_counts[prev] or 0) + 1
            elseif count == 2 then
                rle_code_tblsize = rle_code_tblsize + 1
                rle_codes[rle_code_tblsize] = prev
                rle_code_tblsize = rle_code_tblsize + 1
                rle_codes[rle_code_tblsize] = prev
                rle_code_counts[prev] = (rle_code_counts[prev] or 0) + 2
            elseif count >= 3 then
                rle_code_tblsize = rle_code_tblsize + 1
                local rleCode = (prev ~= 0) and 16 or (count <= 10 and 17 or 18)
                rle_codes[rle_code_tblsize] = rleCode
                rle_code_counts[rleCode] = (rle_code_counts[rleCode] or 0) + 1
                rle_extra_bits_tblsize = rle_extra_bits_tblsize + 1
                rle_extra_bits[rle_extra_bits_tblsize] = (count <= 10) and (count - 3)
                    or (count - 11)
            end

            prev = len :: number
            if len and len ~= 0 then
                rle_code_tblsize = rle_code_tblsize + 1
                rle_codes[rle_code_tblsize] = len
                rle_code_counts[len] = (rle_code_counts[len] or 0) + 1
                count = 0
            else
                count = 1
            end
        end
    end

    return rle_codes, rle_extra_bits, rle_code_counts
end

-- Get the header data of dynamic block.
-- @param lcodes_count The count of each literal/LZ77_length codes.
-- @param dcodes_count The count of each Lz77 distance codes.
-- @return a lots of stuffs.
-- @see RFC1951 Page 12
local function getBlockDynamicHuffmanHeader(lcodes_counts, dcodes_counts)
    local lcodes_huffman_bitlens, lcodes_huffman_codes, max_non_zero_bitlen_lcode =
        getHuffmanBitlenAndCode(lcodes_counts, 15, 285)
    local dcodes_huffman_bitlens, dcodes_huffman_codes, max_non_zero_bitlen_dcode =
        getHuffmanBitlenAndCode(dcodes_counts, 15, 29)

    local rle_deflate_codes, rle_extra_bits, rle_codes_counts = runLengthEncodeHuffmanBitlen(
        lcodes_huffman_bitlens,
        max_non_zero_bitlen_lcode,
        dcodes_huffman_bitlens,
        max_non_zero_bitlen_dcode
    )

    local rle_codes_huffman_bitlens, rle_codes_huffman_codes =
        getHuffmanBitlenAndCode(rle_codes_counts, 7, 18)

    local HCLEN = 0
    for i = 1, 19 do
        local symbol = _rle_codes_huffman_bitlen_order[i]
        local length = rle_codes_huffman_bitlens[symbol] or 0
        if length ~= 0 then
            HCLEN = i
        end
    end

    HCLEN = HCLEN - 4
    local HLIT = max_non_zero_bitlen_lcode + 1 - 257
    local HDIST = max_non_zero_bitlen_dcode + 1 - 1
    if HDIST < 0 then
        HDIST = 0
    end

    return HLIT,
        HDIST,
        HCLEN,
        rle_codes_huffman_bitlens,
        rle_codes_huffman_codes,
        rle_deflate_codes,
        rle_extra_bits,
        lcodes_huffman_bitlens,
        lcodes_huffman_codes,
        dcodes_huffman_bitlens,
        dcodes_huffman_codes
end

-- Get the size of dynamic block without writing any bits into the writer.
-- @param ... Read the source code of GetBlockDynamicHuffmanHeader()
-- @return the bit length of the dynamic block
local function getDynamicHuffmanBlockSize(
    lcodes: { number },
    dcodes: { number },
    HCLEN: number,
    rle_codes_huffman_bitlens: { number },
    rle_deflate_codes: { number },
    lcodes_huffman_bitlens: { number },
    dcodes_huffman_bitlens: { number }
)
    local block_bitlen = 17 -- 1+2+5+5+4
    block_bitlen = block_bitlen + (HCLEN + 4) * 3

    for _, code in rle_deflate_codes do
        block_bitlen = block_bitlen + rle_codes_huffman_bitlens[code]
        if code >= 16 then
            block_bitlen = block_bitlen + ((code == 16) and 2 or (code == 17 and 3 or 7))
        end
    end

    local length_code_count = 0
    for _, code in lcodes do
        local huffman_bitlen = lcodes_huffman_bitlens[code]
        block_bitlen = block_bitlen + huffman_bitlen
        if code > 256 then -- Length code
            length_code_count = length_code_count + 1
            if code > 264 and code < 285 then -- Length code with extra bits
                local extra_bits_bitlen = _literal_deflate_code_to_extra_bitlen[code - 256]
                block_bitlen = block_bitlen + extra_bits_bitlen
            end
            local dist_code = dcodes[length_code_count]
            local dist_huffman_bitlen = dcodes_huffman_bitlens[dist_code]
            block_bitlen = block_bitlen + dist_huffman_bitlen

            if dist_code > 3 then -- dist code with extra bits
                local dist_extra_bits_bitlen = (dist_code - dist_code % 2) / 2 - 1
                block_bitlen = block_bitlen + dist_extra_bits_bitlen
            end
        end
    end
    return block_bitlen
end

-- Write dynamic block.
-- @param ... Read the source code of GetBlockDynamicHuffmanHeader()
local function compressDynamicHuffmanBlock(
    writeBits,
    is_last_block,
    lcodes,
    lextra_bits,
    dcodes,
    dextra_bits,
    HLIT,
    HDIST,
    HCLEN,
    rle_codes_huffman_bitlens,
    rle_codes_huffman_codes,
    rle_deflate_codes,
    rle_extra_bits,
    lcodes_huffman_bitlens,
    lcodes_huffman_codes,
    dcodes_huffman_bitlens,
    dcodes_huffman_codes
)
    writeBits(is_last_block and 1 or 0, 1) -- Last block identifier
    writeBits(2, 2) -- Dynamic Huffman block identifier

    writeBits(HLIT, 5)
    writeBits(HDIST, 5)
    writeBits(HCLEN, 4)

    for i = 1, HCLEN + 4 do
        local symbol = _rle_codes_huffman_bitlen_order[i]
        local length = rle_codes_huffman_bitlens[symbol] or 0
        writeBits(length, 3)
    end

    local rleExtraBitsIndex = 1
    for i = 1, #rle_deflate_codes do
        local code = rle_deflate_codes[i]
        writeBits(rle_codes_huffman_codes[code], rle_codes_huffman_bitlens[code])
        if code >= 16 then
            local extraBits = rle_extra_bits[rleExtraBitsIndex]
            writeBits(extraBits, (code == 16) and 2 or (code == 17 and 3 or 7))
            rleExtraBitsIndex = rleExtraBitsIndex + 1
        end
    end

    local length_code_count = 0
    local length_code_with_extra_count = 0
    local dist_code_with_extra_count = 0

    for i = 1, #lcodes do
        local deflate_codee = lcodes[i]
        local huffman_code = lcodes_huffman_codes[deflate_codee]
        local huffman_bitlen = lcodes_huffman_bitlens[deflate_codee]
        writeBits(huffman_code, huffman_bitlen)
        if deflate_codee > 256 then -- Length code
            length_code_count = length_code_count + 1
            if deflate_codee > 264 and deflate_codee < 285 then
                -- Length code with extra bits
                length_code_with_extra_count = length_code_with_extra_count + 1
                local extra_bits = lextra_bits[length_code_with_extra_count]
                local extra_bits_bitlen = _literal_deflate_code_to_extra_bitlen[deflate_codee - 256]
                writeBits(extra_bits, extra_bits_bitlen)
            end
            -- Write distance code
            local dist_deflate_code = dcodes[length_code_count]
            local dist_huffman_code = dcodes_huffman_codes[dist_deflate_code]
            local dist_huffman_bitlen = dcodes_huffman_bitlens[dist_deflate_code]
            writeBits(dist_huffman_code, dist_huffman_bitlen)

            if dist_deflate_code > 3 then -- dist code with extra bits
                dist_code_with_extra_count = dist_code_with_extra_count + 1
                local dist_extra_bits = dextra_bits[dist_code_with_extra_count]
                local dist_extra_bits_bitlen = (dist_deflate_code - dist_deflate_code % 2) / 2 - 1
                writeBits(dist_extra_bits, dist_extra_bits_bitlen)
            end
        end
    end
end

-- Get the size of fixed block without writing any bits into the writer.
-- @param lcodes literal/LZ77_length deflate codes
-- @param decodes LZ77 distance deflate codes
-- @return the bit length of the fixed block
local function getFixedHuffmanBlockSize(lcodes, dcodes)
    local block_bitlen = 3
    local length_code_count = 0
    for i = 1, #lcodes do
        local code = lcodes[i]
        local huffman_bitlen = _fix_block_literal_huffman_bitlen[code]
        block_bitlen = block_bitlen + huffman_bitlen
        if code > 256 then -- Length code
            length_code_count = length_code_count + 1
            if code > 264 and code < 285 then -- Length code with extra bits
                local extra_bits_bitlen = _literal_deflate_code_to_extra_bitlen[code - 256]
                block_bitlen = block_bitlen + extra_bits_bitlen
            end
            local dist_code = dcodes[length_code_count]
            block_bitlen = block_bitlen + 5

            if dist_code > 3 then -- dist code with extra bits
                local dist_extra_bits_bitlen = (dist_code - dist_code % 2) / 2 - 1
                block_bitlen = block_bitlen + dist_extra_bits_bitlen
            end
        end
    end
    return block_bitlen
end

-- Write fixed block.
-- @param lcodes literal/LZ77_length deflate codes
-- @param decodes LZ77 distance deflate codes
local function compressFixedHuffmanBlock(
    WriteBits,
    is_last_block,
    lcodes,
    lextra_bits,
    dcodes,
    dextra_bits
)
    WriteBits(is_last_block and 1 or 0, 1) -- Last block identifier
    WriteBits(1, 2) -- Fixed Huffman block identifier
    local length_code_count = 0
    local length_code_with_extra_count = 0
    local dist_code_with_extra_count = 0
    for i = 1, #lcodes do
        local deflate_code = lcodes[i]
        local huffman_code = _fix_block_literal_huffman_code[deflate_code]
        local huffman_bitlen = _fix_block_literal_huffman_bitlen[deflate_code]
        WriteBits(huffman_code, huffman_bitlen)
        if deflate_code > 256 then -- Length code
            length_code_count = length_code_count + 1
            if deflate_code > 264 and deflate_code < 285 then
                -- Length code with extra bits
                length_code_with_extra_count = length_code_with_extra_count + 1
                local extra_bits = lextra_bits[length_code_with_extra_count]
                local extra_bits_bitlen = _literal_deflate_code_to_extra_bitlen[deflate_code - 256]
                WriteBits(extra_bits, extra_bits_bitlen)
            end
            -- Write distance code
            local dist_code = dcodes[length_code_count]
            local dist_huffman_code = _fix_block_dist_huffman_code[dist_code]
            WriteBits(dist_huffman_code, 5)

            if dist_code > 3 then -- dist code with extra bits
                dist_code_with_extra_count = dist_code_with_extra_count + 1
                local dist_extra_bits = dextra_bits[dist_code_with_extra_count]
                local dist_extra_bits_bitlen = (dist_code - dist_code % 2) / 2 - 1
                WriteBits(dist_extra_bits, dist_extra_bits_bitlen)
            end
        end
    end
end

-- Do the deflate
-- Currently using a simple way to determine the block size
-- (This is why the compression ratio is little bit worse than zlib when
-- the input size is very large
-- The first block is 64KB, the following block is 32KB.
-- After each block, there is a memory cleanup operation.
-- This is not a fast operation, but it is needed to save memory usage, so
-- the memory usage does not grow unboundly. If the data size is less than
-- 64KB, then memory cleanup won't happen.
-- This function determines whether to use store/fixed/dynamic blocks by
-- calculating the block size of each block type and chooses the smallest one.
local function deflate(
    configs: CompressionConfig?,
    WriteBits,
    WriteString,
    FlushWriter,
    str: string,
    dictionary: Dictionary?
)
    local string_table = {}
    local hash_tables = {}
    local is_last_block = nil
    local block_start
    local block_end
    local bitlen_written
    local total_bitlen = FlushWriter(_FLUSH_MODE_NO_FLUSH)
    local strlen = #str
    local offset

    local level
    local strategy
    if configs then
        if configs.level then
            level = configs.level
        end
        if configs.strategy then
            strategy = configs.strategy
        end
    end

    if not level then
        if strlen < 2048 then
            level = 7
        elseif strlen > 65536 then
            level = 3
        else
            level = 5
        end
    end

    while not is_last_block do
        if not block_start then
            block_start = 1
            block_end = 64 * 1024 - 1
            offset = 0
        else
            block_start = block_end + 1
            block_end = block_end + 32 * 1024
            offset = block_start - 32 * 1024 - 1
        end

        if block_end >= strlen then
            block_end = strlen
            is_last_block = true
        else
            is_last_block = false
        end

        local lcodes, lextra_bits, lcodes_counts, dcodes, dextra_bits, dcodes_counts

        local HLIT, HDIST, HCLEN, rle_codes_huffman_bitlens, rle_codes_huffman_codes, rle_deflate_codes, rle_extra_bits, lcodes_huffman_bitlens, lcodes_huffman_codes, dcodes_huffman_bitlens, dcodes_huffman_codes

        local dynamic_block_bitlen
        local fixed_block_bitlen
        local store_block_bitlen

        if level ~= 0 then
            -- GetBlockLZ77 needs block_start to block_end+3 to be loaded.
            loadStringToTable(str, string_table, block_start, block_end + 3, offset)
            if block_start == 1 and dictionary then
                local dict_string_table = dictionary.string_table
                local dict_strlen = dictionary.strlen
                for i = 0, (-dict_strlen + 1) < -257 and -257 or (-dict_strlen + 1), -1 do
                    string_table[i] = dict_string_table[dict_strlen + i]
                end
            end

            if strategy == 'huffman_only' then
                lcodes = {}
                loadStringToTable(str, lcodes, block_start, block_end, block_start - 1)
                lextra_bits = {}
                lcodes_counts = {}
                lcodes[block_end - block_start + 2] = 256 -- end of block
                for i = 1, block_end - block_start + 2 do
                    local code = lcodes[i]
                    lcodes_counts[code] = (lcodes_counts[code] or 0) + 1
                end
                dcodes = {}
                dextra_bits = {}
                dcodes_counts = {}
            else
                lcodes, lextra_bits, lcodes_counts, dcodes, dextra_bits, dcodes_counts =
                    getBlockLZ77Result(
                        level,
                        string_table,
                        hash_tables,
                        block_start,
                        block_end,
                        offset,
                        dictionary
                    )
            end

            -- LuaFormatter off
            HLIT, HDIST, HCLEN, rle_codes_huffman_bitlens, rle_codes_huffman_codes, rle_deflate_codes, rle_extra_bits, lcodes_huffman_bitlens, lcodes_huffman_codes, dcodes_huffman_bitlens, dcodes_huffman_codes =
                -- LuaFormatter on
                getBlockDynamicHuffmanHeader(lcodes_counts, dcodes_counts)
            dynamic_block_bitlen = getDynamicHuffmanBlockSize(
                lcodes,
                dcodes,
                HCLEN,
                rle_codes_huffman_bitlens,
                rle_deflate_codes,
                lcodes_huffman_bitlens,
                dcodes_huffman_bitlens
            )
            fixed_block_bitlen = getFixedHuffmanBlockSize(lcodes, dcodes)
        end

        store_block_bitlen = getStoreBlockSize(block_start, block_end, total_bitlen)

        local min_bitlen = store_block_bitlen
        min_bitlen = (fixed_block_bitlen and fixed_block_bitlen < min_bitlen) and fixed_block_bitlen
            or min_bitlen
        min_bitlen = (dynamic_block_bitlen and dynamic_block_bitlen < min_bitlen)
                and dynamic_block_bitlen
            or min_bitlen

        if
            level == 0
            or (strategy ~= 'fixed' and strategy ~= 'dynamic' and store_block_bitlen == min_bitlen)
        then
            compressStoreBlock(
                WriteBits,
                WriteString,
                is_last_block,
                str,
                block_start,
                block_end,
                total_bitlen
            )
            total_bitlen = total_bitlen + store_block_bitlen
        elseif
            strategy ~= 'dynamic'
            and (strategy == 'fixed' or fixed_block_bitlen == min_bitlen)
        then
            compressFixedHuffmanBlock(
                WriteBits,
                is_last_block,
                lcodes,
                lextra_bits,
                dcodes,
                dextra_bits
            )
            total_bitlen = total_bitlen + fixed_block_bitlen
        elseif strategy == 'dynamic' or dynamic_block_bitlen == min_bitlen then
            compressDynamicHuffmanBlock(
                WriteBits,
                is_last_block,
                lcodes,
                lextra_bits,
                dcodes,
                dextra_bits,
                HLIT,
                HDIST,
                HCLEN,
                rle_codes_huffman_bitlens,
                rle_codes_huffman_codes,
                rle_deflate_codes,
                rle_extra_bits,
                lcodes_huffman_bitlens,
                lcodes_huffman_codes,
                dcodes_huffman_bitlens,
                dcodes_huffman_codes
            )
            total_bitlen = total_bitlen + dynamic_block_bitlen
        end

        if is_last_block then
            bitlen_written = FlushWriter(_FLUSH_MODE_NO_FLUSH)
        else
            bitlen_written = FlushWriter(_FLUSH_MODE_MEMORY_CLEANUP)
        end

        if _G.DEV then
            -- selene: allow(incorrect_standard_library_use)
            assert(bitlen_written == total_bitlen)
        end

        -- Memory clean up, so memory consumption does not always grow linearly
        -- , even if input string is > 64K.
        -- Not a very efficient operation, but this operation won't happen
        -- when the input data size is less than 64K.
        if not is_last_block then
            local j
            if dictionary and block_start == 1 then
                j = 0
                while string_table[j] do
                    string_table[j] = nil
                    j = j - 1
                end
            end
            dictionary = nil
            j = 1
            for i = block_end - 32767, block_end do
                string_table[j] = string_table[i - offset]
                j = j + 1
            end

            for k, t in pairs(hash_tables) do
                local tSize = #t
                if tSize > 0 and block_end + 1 - t[1] > 32768 then
                    if tSize == 1 then
                        hash_tables[k] = nil
                    else
                        local new = {}
                        local newSize = 0
                        for i = 2, tSize do
                            j = t[i]
                            if block_end + 1 - j <= 32768 then
                                newSize = newSize + 1
                                new[newSize] = j
                            end
                        end
                        hash_tables[k] = new
                    end
                end
            end
        end
    end
end

--- The description to compression configuration table. <br>
-- Any field can be nil to use its default. <br>
-- Table with keys other than those below is an invalid table.
-- @class table
-- @name compression_configs
-- @field level The compression level ranged from 0 to 9. 0 is no compression.
-- 9 is the slowest but best compression. Use nil for default level.
-- @field strategy The compression strategy. "fixed" to only use fixed deflate
-- compression block. "dynamic" to only use dynamic block. "huffman_only" to
-- do no LZ77 compression. Only do huffman compression.
export type CompressionConfig = {
    -- from 0 to 9
    level: number,
    strategy: CompressionStrategy,
}
export type CompressionStrategy = 'fixed' | 'dynamic' | 'huffman_only'

-- @see LibDeflate.compressDeflate(str, configs)
-- @see LibDeflate.compressDeflateWithDict(str, dictionary, configs)
local function compressDeflateInternal(
    str: string,
    dictionary: Dictionary?,
    configs: CompressionConfig?
)
    local WriteBits, WriteString, FlushWriter = createWriter()
    deflate(configs, WriteBits, WriteString, FlushWriter, str, dictionary)
    local total_bitlen, result = FlushWriter(_FLUSH_MODE_OUTPUT)
    local padding_bitlen = (8 - total_bitlen % 8) % 8
    return result, padding_bitlen
end

-- @see LibDeflate.compressZlib
-- @see LibDeflate.compressZlibWithDict
local function compressZlibInternal(
    str: string,
    dictionary: Dictionary?,
    configs: CompressionConfig?
)
    local WriteBits, WriteString, FlushWriter = createWriter()

    local CM = 8 -- Compression method
    local CINFO = 7 -- Window Size = 32K
    local CMF = CINFO * 16 + CM
    WriteBits(CMF, 8)

    local FDIST = dictionary and 1 or 0
    local FLEVEL = 2 -- Default compression
    local FLG = FLEVEL * 64 + FDIST * 32
    local FCHECK = (31 - (CMF * 256 + FLG) % 31)
    -- The FCHECK value must be such that CMF and FLG,
    -- when viewed as a 16-bit unsigned integer stored
    -- in MSB order (CMF*256 + FLG), is a multiple of 31.
    FLG = FLG + FCHECK
    WriteBits(FLG, 8)

    if FDIST == 1 then
        local adler32 = (dictionary :: Dictionary).adler32
        local byte0 = adler32 % 256
        adler32 = (adler32 - byte0) / 256
        local byte1 = adler32 % 256
        adler32 = (adler32 - byte1) / 256
        local byte2 = adler32 % 256
        adler32 = (adler32 - byte2) / 256
        local byte3 = adler32 % 256
        WriteBits(byte3, 8)
        WriteBits(byte2, 8)
        WriteBits(byte1, 8)
        WriteBits(byte0, 8)
    end

    deflate(configs, WriteBits, WriteString, FlushWriter, str, dictionary)
    FlushWriter(_FLUSH_MODE_BYTE_BOUNDARY)

    local adler32 = LibDeflate.adler32(str)

    -- Most significant byte first
    local byte3 = adler32 % 256
    adler32 = (adler32 - byte3) / 256
    local byte2 = adler32 % 256
    adler32 = (adler32 - byte2) / 256
    local byte1 = adler32 % 256
    adler32 = (adler32 - byte1) / 256
    local byte0 = adler32 % 256

    WriteBits(byte0, 8)
    WriteBits(byte1, 8)
    WriteBits(byte2, 8)
    WriteBits(byte3, 8)
    local total_bitlen, result = FlushWriter(_FLUSH_MODE_OUTPUT)
    local padding_bitlen = (8 - total_bitlen % 8) % 8
    return result, padding_bitlen
end

--- Compress using the raw deflate format.
-- @param str [string] The data to be compressed.
-- @param configs [table/nil] The configuration table to control the compression
-- . If nil, use the default configuration.
-- @return [string] The compressed data.
-- @return [integer] The number of bits padded at the end of output.
-- 0 <= bits < 8  <br>
-- This means the most significant "bits" of the last byte of the returned
-- compressed data are padding bits and they don't affect decompression.
-- You don't need to use this value unless you want to do some postprocessing
-- to the compressed data.
-- @see compression_configs
-- @see LibDeflate.decompressDeflate
function LibDeflate.compressDeflate(str: string, configs: CompressionConfig?)
    local arg_valid, arg_err = isValidArguments(str, false, nil, true, configs)
    if not arg_valid then
        error(`Usage: LibDeflate.compressDeflate(str, configs): {arg_err}`, 2)
    end
    return compressDeflateInternal(str, nil, configs)
end

--- Compress using the raw deflate format with a preset dictionary.
-- @param str [string] The data to be compressed.
-- @param dictionary [table] The preset dictionary produced by
-- LibDeflate.createDictionary
-- @param configs [table/nil] The configuration table to control the compression
-- . If nil, use the default configuration.
-- @return [string] The compressed data.
-- @return [integer] The number of bits padded at the end of output.
-- 0 <= bits < 8  <br>
-- This means the most significant "bits" of the last byte of the returned
-- compressed data are padding bits and they don't affect decompression.
-- You don't need to use this value unless you want to do some postprocessing
-- to the compressed data.
-- @see compression_configs
-- @see LibDeflate.createDictionary
-- @see LibDeflate.decompressDeflateWithDict
function LibDeflate.compressDeflateWithDict(
    str: string,
    dictionary: Dictionary,
    configs: CompressionConfig?
)
    local arg_valid, arg_err = isValidArguments(str, true, dictionary, true, configs)
    if not arg_valid then
        error(
            ('Usage: LibDeflate.compressDeflateWithDict' .. `(str, dictionary, configs): {arg_err}`),
            2
        )
    end
    return compressDeflateInternal(str, dictionary, configs)
end

--- Compress using the zlib format.
-- @param str [string] the data to be compressed.
-- @param configs [table/nil] The configuration table to control the compression
-- . If nil, use the default configuration.
-- @return [string] The compressed data.
-- @return [integer] The number of bits padded at the end of output.
-- Should always be 0.
-- Zlib formatted compressed data never has padding bits at the end.
-- @see compression_configs
-- @see LibDeflate.decompressZlib
function LibDeflate.compressZlib(str: string, configs: CompressionConfig?)
    local arg_valid, arg_err = isValidArguments(str, false, nil, true, configs)
    if not arg_valid then
        error(`Usage: LibDeflate.compressZlib(str, configs): {arg_err}`, 2)
    end
    return compressZlibInternal(str, nil, configs)
end

--- Compress using the zlib format with a preset dictionary.
-- @param str [string] the data to be compressed.
-- @param dictionary [table] A preset dictionary produced
-- by LibDeflate.createDictionary()
-- @param configs [table/nil] The configuration table to control the compression
-- . If nil, use the default configuration.
-- @return [string] The compressed data.
-- @return [integer] The number of bits padded at the end of output.
-- Should always be 0.
-- Zlib formatted compressed data never has padding bits at the end.
-- @see compression_configs
-- @see LibDeflate.createDictionary
-- @see LibDeflate.decompressZlibWithDict
function LibDeflate.compressZlibWithDict(
    str: string,
    dictionary: Dictionary,
    configs: CompressionConfig?
)
    local arg_valid, arg_err = isValidArguments(str, true, dictionary, true, configs)
    if not arg_valid then
        error(`Usage: LibDeflate.compressZlibWithDict(str, dictionary, configs): {arg_err}`, 2)
    end
    return compressZlibInternal(str, dictionary, configs)
end

--[[ --------------------------------------------------------------------------
      Decompress code
  --]]
--------------------------------------------------------------------------

--[[
      Create a reader to easily reader stuffs as the unit of bits.
      Return values:
      1. ReadBits(bitlen)
      2. ReadBytes(bytelen, buffer, buffer_size)
      3. Decode(huffman_bitlen_count, huffman_symbol, min_bitlen)
      4. ReaderBitlenLeft()
      5. SkipToByteBoundary()
  --]]
local function createReader(input_string: string)
    local input = input_string
    local input_strlen = #input_string
    local input_next_byte_pos = 1
    local cache_bitlen = 0
    local cache = 0

    -- Read some bits.
    -- To improve speed, this function does not
    -- check if the input has been exhausted.
    -- Use ReaderBitlenLeft() < 0 to check it.
    -- @param bitlen the number of bits to read
    -- @return the data is read.
    local function readBits(bitlen: number): number
        local rshift_mask = _pow2[bitlen]
        local code
        if bitlen <= cache_bitlen then
            code = cache % rshift_mask
            cache = (cache - code) / rshift_mask
            cache_bitlen = cache_bitlen - bitlen
        else -- Whether input has been exhausted is not checked.
            local lshift_mask = _pow2[cache_bitlen]
            local byte1, byte2, byte3, byte4 =
                string_byte(input, input_next_byte_pos, input_next_byte_pos + 3)
            -- This requires lua number to be at least double ()
            cache = cache
                + (
                        (byte1 or 0)
                        + (byte2 or 0) * 256
                        + (byte3 or 0) * 65536
                        + (byte4 or 0) * 16777216
                    )
                    * lshift_mask
            input_next_byte_pos = input_next_byte_pos + 4
            cache_bitlen = cache_bitlen + 32 - bitlen
            code = cache % rshift_mask
            cache = (cache - code) / rshift_mask
        end
        return code
    end

    -- Read some bytes from the reader.
    -- Assume reader is on the byte boundary.
    -- @param bytelen The number of bytes to be read.
    -- @param buffer The byte read will be stored into this buffer.
    -- @param buffer_size The buffer will be modified starting from
    --	buffer[buffer_size+1], ending at buffer[buffer_size+bytelen-1]
    -- @return the new buffer_size
    local function readBytes(bytelen: number, buffer: { string }, buffer_size: number)
        if _G.DEV then
            -- selene: allow(incorrect_standard_library_use)
            assert(cache_bitlen % 8 == 0)
        end

        local byte_from_cache = (cache_bitlen / 8 < bytelen) and (cache_bitlen / 8) or bytelen
        for _ = 1, byte_from_cache do
            local byte = cache % 256
            buffer_size = buffer_size + 1
            buffer[buffer_size] = string_char(byte)
            cache = (cache - byte) / 256
        end
        cache_bitlen = cache_bitlen - byte_from_cache * 8
        bytelen = bytelen - byte_from_cache
        if (input_strlen - input_next_byte_pos - bytelen + 1) * 8 + cache_bitlen < 0 then
            return -1 -- out of input
        end
        for i = input_next_byte_pos, input_next_byte_pos + bytelen - 1 do
            buffer_size = buffer_size + 1
            buffer[buffer_size] = string_sub(input, i, i)
        end

        input_next_byte_pos = input_next_byte_pos + bytelen
        return buffer_size
    end

    -- Decode huffman code
    -- To improve speed, this function does not check
    -- if the input has been exhausted.
    -- Use ReaderBitlenLeft() < 0 to check it.
    -- Credits for Mark Adler. This code is from puff:Decode()
    -- @see puff:Decode(...)
    -- @param huffman_bitlen_count
    -- @param huffman_symbol
    -- @param min_bitlen The minimum huffman bit length of all symbols
    -- @return The decoded deflate code.
    --	Negative value is returned if decoding fails.
    local function decode(huffman_bitlen_counts, huffman_symbols, min_bitlen)
        local code = 0
        local first = 0
        local index = 0
        local count
        if min_bitlen > 0 then
            if cache_bitlen < 15 and input then
                local lshift_mask = _pow2[cache_bitlen]
                local byte1, byte2, byte3, byte4 =
                    string_byte(input, input_next_byte_pos, input_next_byte_pos + 3)
                -- This requires lua number to be at least double ()
                cache = cache
                    + (
                            (byte1 or 0)
                            + (byte2 or 0) * 256
                            + (byte3 or 0) * 65536
                            + (byte4 or 0) * 16777216
                        )
                        * lshift_mask
                input_next_byte_pos = input_next_byte_pos + 4
                cache_bitlen = cache_bitlen + 32
            end

            local rshift_mask = _pow2[min_bitlen]
            cache_bitlen = cache_bitlen - min_bitlen
            code = cache % rshift_mask
            cache = (cache - code) / rshift_mask
            -- Reverse the bits
            code = _reverse_bits_tbl[min_bitlen][code]

            count = huffman_bitlen_counts[min_bitlen]
            if code < count then
                return huffman_symbols[code]
            end
            index = count
            first = count * 2
            code = code * 2
        end

        for bitlen = min_bitlen + 1, 15 do
            local bit
            bit = cache % 2
            cache = (cache - bit) / 2
            cache_bitlen = cache_bitlen - 1

            code = (bit == 1) and (code + 1 - code % 2) or code
            count = huffman_bitlen_counts[bitlen] or 0
            local diff = code - first
            if diff < count then
                return huffman_symbols[index + diff]
            end
            index = index + count
            first = first + count
            first = first * 2
            code = code * 2
        end
        -- invalid literal/length or distance code
        -- in fixed or dynamic block (run out of code)
        return -10
    end

    local function readerBitlenLeft()
        return (input_strlen - input_next_byte_pos + 1) * 8 + cache_bitlen
    end

    local function skipToByteBoundary()
        local skipped_bitlen = cache_bitlen % 8
        local rshift_mask = _pow2[skipped_bitlen]
        cache_bitlen = cache_bitlen - skipped_bitlen
        cache = (cache - cache % rshift_mask) / rshift_mask
    end

    return readBits, readBytes, decode, readerBitlenLeft, skipToByteBoundary
end

type DeflateState = {
    ReadBits: (number) -> number,
    ReadBytes: (number, { string }, number) -> number,
    Decode: ({ number }, { number }, number) -> number,
    ReaderBitlenLeft: () -> number,
    SkipToByteBoundary: () -> (),
    buffer_size: number,
    buffer: { string },
    result_buffer: { string },
    dictionary: Dictionary?,
}

-- Create a deflate state, so I can pass in less arguments to functions.
-- @param str the whole string to be decompressed.
-- @param dictionary The preset dictionary. nil if not provided.
--		This dictionary should be produced by LibDeflate.createDictionary(str)
-- @return The decomrpess state.
local function createDecompressState(str: string, dictionary: Dictionary?): DeflateState
    local ReadBits, ReadBytes, Decode, ReaderBitlenLeft, SkipToByteBoundary = createReader(str)
    local state = {
        ReadBits = ReadBits,
        ReadBytes = ReadBytes,
        Decode = Decode,
        ReaderBitlenLeft = ReaderBitlenLeft,
        SkipToByteBoundary = SkipToByteBoundary,
        buffer_size = 0,
        buffer = {},
        result_buffer = {},
        dictionary = dictionary,
    }
    return state
end

-- Get the stuffs needed to decode huffman codes
-- @see puff.c:construct(...)
-- @param huffman_bitlen The huffman bit length of the huffman codes.
-- @param max_symbol The maximum symbol
-- @param max_bitlen The min huffman bit length of all codes
-- @return zero or positive for success, negative for failure.
-- @return The count of each huffman bit length.
-- @return A table to convert huffman codes to deflate codes.
-- @return The minimum huffman bit length.
local function getHuffmanForDecode(
    huffman_bitlens: { number },
    max_symbol: number,
    max_bitlen: number
): (number, { number }?, { number }?, number?)
    local huffman_bitlen_counts = {}
    local min_bitlen = max_bitlen
    for symbol = 0, max_symbol do
        local bitlen = huffman_bitlens[symbol] or 0
        min_bitlen = (bitlen > 0 and bitlen < min_bitlen) and bitlen or min_bitlen
        huffman_bitlen_counts[bitlen] = (huffman_bitlen_counts[bitlen] or 0) + 1
    end

    if huffman_bitlen_counts[0] == max_symbol + 1 then -- No Codes
        return 0, huffman_bitlen_counts, {}, 0 -- Complete, but decode will fail
    end

    local left = 1
    for len = 1, max_bitlen do
        left = left * 2
        left = left - (huffman_bitlen_counts[len] or 0)
        if left < 0 then
            return left -- Over-subscribed, return negative
        end
    end

    -- Generate offsets info symbol table for each length for sorting
    local offsets = {}
    offsets[1] = 0
    for len = 1, max_bitlen - 1 do
        offsets[len + 1] = offsets[len] + (huffman_bitlen_counts[len] or 0)
    end

    local huffman_symbols = {}
    for symbol = 0, max_symbol do
        local bitlen = huffman_bitlens[symbol] or 0
        if bitlen ~= 0 then
            local offset = offsets[bitlen]
            huffman_symbols[offset] = symbol
            offsets[bitlen] = offsets[bitlen] + 1
        end
    end

    -- Return zero for complete set, positive for incomplete set.
    return left, huffman_bitlen_counts, huffman_symbols, min_bitlen
end

-- Decode a fixed or dynamic huffman blocks, excluding last block identifier
-- and block type identifer.
-- @see puff.c:codes()
-- @param state decompression state that will be modified by this function.
--	@see CreateDecompressState
-- @param ... Read the source code
-- @return 0 on success, other value on failure.
local function decodeUntilEndOfBlock(
    state: DeflateState,
    lcodes_huffman_bitlens: { number },
    lcodes_huffman_symbols: { number },
    lcodes_huffman_min_bitlen: number,
    dcodes_huffman_bitlens: { number },
    dcodes_huffman_symbols: { number },
    dcodes_huffman_min_bitlen: number
)
    local buffer, buffer_size, readBits, decode, readerBitlenLeft, resultBuffer =
        state.buffer,
        state.buffer_size,
        state.ReadBits,
        state.Decode,
        state.ReaderBitlenLeft,
        state.result_buffer
    local dictionary = state.dictionary
    local dict_string_table
    local dict_strlen

    local buffer_end = 1
    if dictionary and not buffer[0] then
        -- If there is a dictionary, copy the last 258 bytes into
        -- the string_table to make the copy in the main loop quicker.
        -- This is done only once per decompression.
        dict_string_table = dictionary.string_table
        dict_strlen = dictionary.strlen
        buffer_end = -dict_strlen + 1
        for i = 0, (-dict_strlen + 1) < -257 and -257 or (-dict_strlen + 1), -1 do
            buffer[i] = _byte_to_char[dict_string_table[dict_strlen + i]]
        end
    end

    repeat
        local symbol =
            decode(lcodes_huffman_bitlens, lcodes_huffman_symbols, lcodes_huffman_min_bitlen)
        if symbol < 0 or symbol > 285 then
            -- invalid literal/length or distance code in fixed or dynamic block
            return -10
        elseif symbol < 256 then -- Literal
            buffer_size = buffer_size + 1
            buffer[buffer_size] = _byte_to_char[symbol]
        elseif symbol > 256 then -- Length code
            symbol = symbol - 256
            local bitlen = _literal_deflate_code_to_base_len[symbol]
            bitlen = (symbol >= 8)
                    and (bitlen + readBits(_literal_deflate_code_to_extra_bitlen[symbol]))
                or bitlen
            symbol =
                decode(dcodes_huffman_bitlens, dcodes_huffman_symbols, dcodes_huffman_min_bitlen)
            if symbol < 0 or symbol > 29 then
                -- invalid literal/length or distance code in fixed or dynamic block
                return -10
            end
            local dist = _dist_deflate_code_to_base_dist[symbol]
            dist = (dist > 4) and (dist + readBits(_dist_deflate_code_to_extra_bitlen[symbol]))
                or dist

            local char_buffer_index = buffer_size - dist + 1
            if char_buffer_index < buffer_end then
                -- distance is too far back in fixed or dynamic block
                return -11
            end
            if char_buffer_index >= -257 then
                for _ = 1, bitlen do
                    buffer_size = buffer_size + 1
                    buffer[buffer_size] = buffer[char_buffer_index]
                    char_buffer_index = char_buffer_index + 1
                end
            else
                char_buffer_index = dict_strlen + char_buffer_index
                for _ = 1, bitlen do
                    buffer_size = buffer_size + 1
                    buffer[buffer_size] = _byte_to_char[dict_string_table[char_buffer_index]]
                    char_buffer_index = char_buffer_index + 1
                end
            end
        end

        if readerBitlenLeft() < 0 then
            return 2 -- available inflate data did not terminate
        end

        if buffer_size >= 65536 then
            resultBuffer[#resultBuffer + 1] = table_concat(buffer, '', 1, 32768)
            for i = 32769, buffer_size do
                buffer[i - 32768] = buffer[i]
            end
            buffer_size = buffer_size - 32768
            buffer[buffer_size + 1] = nil
            -- NOTE: buffer[32769..end] and buffer[-257..0] are not cleared.
            -- This is why "buffer_size" variable is needed.
        end
    until symbol == 256

    state.buffer_size = buffer_size

    return 0
end

-- Decompress a store block
-- @param state decompression state that will be modified by this function.
-- @return 0 if succeeds, other value if fails.
local function decompressStoreBlock(state: DeflateState): number
    local buffer, buffer_size, readBits, readBytes, readerBitlenLeft, skipToByteBoundary, resultBuffer =
        state.buffer,
        state.buffer_size,
        state.ReadBits,
        state.ReadBytes,
        state.ReaderBitlenLeft,
        state.SkipToByteBoundary,
        state.result_buffer

    skipToByteBoundary()
    local bytelen = readBits(16)
    if readerBitlenLeft() < 0 then
        return 2 -- available inflate data did not terminate
    end
    local bytelenComp = readBits(16)
    if readerBitlenLeft() < 0 then
        return 2 -- available inflate data did not terminate
    end

    if bytelen % 256 + bytelenComp % 256 ~= 255 then
        return -2 -- Not one's complement
    end
    if (bytelen - bytelen % 256) / 256 + (bytelenComp - bytelenComp % 256) / 256 ~= 255 then
        return -2 -- Not one's complement
    end

    -- Note that ReadBytes will skip to the next byte boundary first.
    buffer_size = readBytes(bytelen, buffer, buffer_size)
    if buffer_size < 0 then
        return 2 -- available inflate data did not terminate
    end

    -- memory clean up when there are enough bytes in the buffer.
    if buffer_size >= 65536 then
        resultBuffer[#resultBuffer + 1] = table_concat(buffer, '', 1, 32768)
        for i = 32769, buffer_size do
            buffer[i - 32768] = buffer[i]
        end
        buffer_size = buffer_size - 32768
        buffer[buffer_size + 1] = nil
    end
    state.buffer_size = buffer_size
    return 0
end

-- Decompress a fixed block
-- @param state decompression state that will be modified by this function.
-- @return 0 if succeeds other value if fails.
local function decompressFixBlock(state: DeflateState)
    return decodeUntilEndOfBlock(
        state,
        _fix_block_literal_huffman_bitlen_count,
        _fix_block_literal_huffman_to_deflate_code,
        7,
        _fix_block_dist_huffman_bitlen_count,
        _fix_block_dist_huffman_to_deflate_code,
        5
    )
end

-- Decompress a dynamic block
-- @param state decompression state that will be modified by this function.
-- @return 0 if success, other value if fails.
local function decompressDynamicBlock(state: DeflateState)
    local readBits, decode = state.ReadBits, state.Decode
    local nlen = readBits(5) + 257
    local ndist = readBits(5) + 1
    local ncode = readBits(4) + 4
    if nlen > 286 or ndist > 30 then
        -- dynamic block code description: too many length or distance codes
        return -3
    end

    local rle_codes_huffman_bitlens = {}

    for i = 1, ncode do
        rle_codes_huffman_bitlens[_rle_codes_huffman_bitlen_order[i]] = readBits(3)
    end

    local rle_codes_err, rle_codes_huffman_bitlen_counts, rle_codes_huffman_symbols, rle_codes_huffman_min_bitlen =
        getHuffmanForDecode(rle_codes_huffman_bitlens, 18, 7)
    if rle_codes_err ~= 0 then -- Require complete code set here
        -- dynamic block code description: code lengths codes incomplete
        return -4
    end

    local lcodes_huffman_bitlens = {}
    local dcodes_huffman_bitlens = {}
    -- Read length/literal and distance code length tables
    local index = 0
    while index < nlen + ndist do
        local symbol -- Decoded value
        local bitlen -- Last length to repeat

        symbol = decode(
            rle_codes_huffman_bitlen_counts :: { number },
            rle_codes_huffman_symbols :: { number },
            rle_codes_huffman_min_bitlen :: number
        )

        if symbol < 0 then
            return symbol -- Invalid symbol
        elseif symbol < 16 then
            if index < nlen then
                lcodes_huffman_bitlens[index] = symbol
            else
                dcodes_huffman_bitlens[index - nlen] = symbol
            end
            index = index + 1
        else
            bitlen = 0
            if symbol == 16 then
                if index == 0 then
                    -- dynamic block code description: repeat lengths
                    -- with no first length
                    return -5
                end
                if index - 1 < nlen then
                    bitlen = lcodes_huffman_bitlens[index - 1]
                else
                    bitlen = dcodes_huffman_bitlens[index - nlen - 1]
                end
                symbol = 3 + readBits(2)
            elseif symbol == 17 then -- Repeat zero 3..10 times
                symbol = 3 + readBits(3)
            else -- == 18, repeat zero 11.138 times
                symbol = 11 + readBits(7)
            end
            if index + symbol > nlen + ndist then
                -- dynamic block code description:
                -- repeat more than specified lengths
                return -6
            end
            while symbol > 0 do -- Repeat last or zero symbol times
                symbol = symbol - 1
                if index < nlen then
                    lcodes_huffman_bitlens[index] = bitlen
                else
                    dcodes_huffman_bitlens[index - nlen] = bitlen
                end
                index = index + 1
            end
        end
    end

    if (lcodes_huffman_bitlens[256] or 0) == 0 then
        -- dynamic block code description: missing end-of-block code
        return -9
    end

    local lcodes_err, lcodes_huffman_bitlen_counts, lcodes_huffman_symbols, lcodes_huffman_min_bitlen =
        getHuffmanForDecode(lcodes_huffman_bitlens, nlen - 1, 15)

    -- deviation: re-cast to satisfy type checker
    local lcodes_huffman_bitlen_counts = lcodes_huffman_bitlen_counts :: { number }
    local lcodes_huffman_symbols = lcodes_huffman_symbols :: { number }
    local lcodes_huffman_min_bitlen = lcodes_huffman_min_bitlen :: number

    -- dynamic block code description: invalid literal/length code lengths,
    -- Incomplete code ok only for single length 1 code
    if
        lcodes_err ~= 0
        and (
            lcodes_err < 0
            or nlen
                ~= (lcodes_huffman_bitlen_counts[0] or 0) + (lcodes_huffman_bitlen_counts[1] or 0)
        )
    then
        return -7
    end

    local dcodes_err, dcodes_huffman_bitlen_counts, dcodes_huffman_symbols, dcodes_huffman_min_bitlen =
        getHuffmanForDecode(dcodes_huffman_bitlens, ndist - 1, 15)

    -- deviation: re-cast to satisfy type checker
    local dcodes_huffman_bitlen_counts = dcodes_huffman_bitlen_counts :: { number }
    local dcodes_huffman_symbols = dcodes_huffman_symbols :: { number }
    local dcodes_huffman_min_bitlen = dcodes_huffman_min_bitlen :: number

    -- dynamic block code description: invalid distance code lengths,
    -- Incomplete code ok only for single length 1 code
    if
        dcodes_err ~= 0
        and (
            dcodes_err < 0
            or ndist
                ~= (dcodes_huffman_bitlen_counts[0] or 0) + (dcodes_huffman_bitlen_counts[1] or 0)
        )
    then
        return -8
    end

    -- Build buffman table for literal/length codes
    return decodeUntilEndOfBlock(
        state,
        lcodes_huffman_bitlen_counts,
        lcodes_huffman_symbols,
        lcodes_huffman_min_bitlen,
        dcodes_huffman_bitlen_counts,
        dcodes_huffman_symbols,
        dcodes_huffman_min_bitlen
    )
end

-- Decompress a deflate stream
-- @param state: a decompression state
-- @return the decompressed string if succeeds. nil if fails.
local function inflate(state: DeflateState): (string?, number?)
    local readBits = state.ReadBits

    local is_last_block
    while not is_last_block do
        is_last_block = (readBits(1) == 1)
        local block_type = readBits(2)
        local status
        if block_type == 0 then
            status = decompressStoreBlock(state)
        elseif block_type == 1 then
            status = decompressFixBlock(state)
        elseif block_type == 2 then
            status = decompressDynamicBlock(state)
        else
            return nil, -1 -- invalid block type (type == 3)
        end
        if status ~= 0 then
            return nil, status
        end
    end

    state.result_buffer[#state.result_buffer + 1] =
        table_concat(state.buffer, '', 1, state.buffer_size)
    local result = table_concat(state.result_buffer)
    return result
end

-- @see LibDeflate.decompressDeflate(str)
-- @see LibDeflate.decompressDeflateWithDict(str, dictionary)
local function decompressDeflateInternal(str: string, dictionary: Dictionary?): (string?, number?)
    local state = createDecompressState(str, dictionary)
    local result, status = inflate(state)
    if not result then
        return nil, status
    end

    local bitlen_left = state.ReaderBitlenLeft()
    local bytelen_left = (bitlen_left - bitlen_left % 8) / 8
    return result, bytelen_left
end

-- @see LibDeflate.decompressZlib(str)
-- @see LibDeflate.decompressZlibWithDict(str)
local function decompressZlibInternal(str: string, dictionary: Dictionary?): (string?, number?)
    local state = createDecompressState(str, dictionary)
    local readBits = state.ReadBits

    local CMF = readBits(8)
    if state.ReaderBitlenLeft() < 0 then
        return nil, 2 -- available inflate data did not terminate
    end
    local CM = CMF % 16
    local CINFO = (CMF - CM) / 16
    if CM ~= 8 then
        return nil, -12 -- invalid compression method
    end
    if CINFO > 7 then
        return nil, -13 -- invalid window size
    end

    local FLG = readBits(8)
    if state.ReaderBitlenLeft() < 0 then
        return nil, 2 -- available inflate data did not terminate
    end
    if (CMF * 256 + FLG) % 31 ~= 0 then
        return nil, -14 -- invalid header checksum
    end

    local FDIST = ((FLG - FLG % 32) / 32 % 2)

    if FDIST == 1 then
        if not dictionary then
            return nil, -16 -- need dictonary, but dictionary is not provided.
        end
        local byte3 = readBits(8)
        local byte2 = readBits(8)
        local byte1 = readBits(8)
        local byte0 = readBits(8)
        local actual_adler32 = byte3 * 16777216 + byte2 * 65536 + byte1 * 256 + byte0
        if state.ReaderBitlenLeft() < 0 then
            return nil, 2 -- available inflate data did not terminate
        end
        if not isEqualAdler32(actual_adler32, dictionary.adler32) then
            return nil, -17 -- dictionary adler32 does not match
        end
    end
    local result, status = inflate(state)
    if not result then
        return nil, status
    end
    state.SkipToByteBoundary()

    local adler_byte0 = readBits(8)
    local adler_byte1 = readBits(8)
    local adler_byte2 = readBits(8)
    local adler_byte3 = readBits(8)
    if state.ReaderBitlenLeft() < 0 then
        return nil, 2 -- available inflate data did not terminate
    end

    local adler32_expected = adler_byte0 * 16777216
        + adler_byte1 * 65536
        + adler_byte2 * 256
        + adler_byte3
    local adler32_actual = LibDeflate.adler32(result)
    if not isEqualAdler32(adler32_expected, adler32_actual) then
        return nil, -15 -- Adler32 checksum does not match
    end

    local bitlen_left = state.ReaderBitlenLeft()
    local bytelen_left = (bitlen_left - bitlen_left % 8) / 8
    return result, bytelen_left
end

--- Decompress a raw deflate compressed data.
-- @param str [string] The data to be decompressed.
-- @return [string/nil] If the decompression succeeds, return the decompressed
-- data. If the decompression fails, return nil. You should check if this return
-- value is non-nil to know if the decompression succeeds.
-- @return [integer] If the decompression succeeds, return the number of
-- unprocessed bytes in the input compressed data. This return value is a
-- positive integer if the input data is a valid compressed data appended by an
-- arbitary non-empty string. This return value is 0 if the input data does not
-- contain any extra bytes.<br>
-- If the decompression fails (The first return value of this function is nil),
-- this return value is undefined.
-- @see LibDeflate.compressDeflate
function LibDeflate.decompressDeflate(str: string): (string?, number?)
    local arg_valid, arg_err = isValidArguments(str)
    if not arg_valid then
        error('Usage: LibDeflate.decompressDeflate(str): ' .. arg_err :: string, 2)
    end
    return decompressDeflateInternal(str)
end

--- Decompress a raw deflate compressed data with a preset dictionary.
-- @param str [string] The data to be decompressed.
-- @param dictionary [table] The preset dictionary used by
-- LibDeflate.compressDeflateWithDict when the compressed data is produced.
-- Decompression and compression must use the same dictionary.
-- Otherwise wrong decompressed data could be produced without generating any
-- error.
-- @return [string/nil] If the decompression succeeds, return the decompressed
-- data. If the decompression fails, return nil. You should check if this return
-- value is non-nil to know if the decompression succeeds.
-- @return [integer] If the decompression succeeds, return the number of
-- unprocessed bytes in the input compressed data. This return value is a
-- positive integer if the input data is a valid compressed data appended by an
-- arbitary non-empty string. This return value is 0 if the input data does not
-- contain any extra bytes.<br>
-- If the decompression fails (The first return value of this function is nil),
-- this return value is undefined.
-- @see LibDeflate.compressDeflateWithDict
function LibDeflate.decompressDeflateWithDict(
    str: string,
    dictionary: Dictionary
): (string?, number?)
    local arg_valid, arg_err = isValidArguments(str, true, dictionary)
    if not arg_valid then
        error(
            'Usage: LibDeflate.decompressDeflateWithDict(str, dictionary): ' .. arg_err :: string,
            2
        )
    end
    return decompressDeflateInternal(str, dictionary)
end

--- Decompress a zlib compressed data.
-- @param str [string] The data to be decompressed
-- @return [string/nil] If the decompression succeeds, return the decompressed
-- data. If the decompression fails, return nil. You should check if this return
-- value is non-nil to know if the decompression succeeds.
-- @return [integer] If the decompression succeeds, return the number of
-- unprocessed bytes in the input compressed data. This return value is a
-- positive integer if the input data is a valid compressed data appended by an
-- arbitary non-empty string. This return value is 0 if the input data does not
-- contain any extra bytes.<br>
-- If the decompression fails (The first return value of this function is nil),
-- this return value is undefined.
-- @see LibDeflate.compressZlib
function LibDeflate.decompressZlib(str: string): (string?, number?)
    local arg_valid, arg_err = isValidArguments(str)
    if not arg_valid then
        error('Usage: LibDeflate.decompressZlib(str): ' .. arg_err :: string, 2)
    end
    return decompressZlibInternal(str)
end

--- Decompress a zlib compressed data with a preset dictionary.
-- @param str [string] The data to be decompressed
-- @param dictionary [table] The preset dictionary used by
-- LibDeflate.compressDeflateWithDict when the compressed data is produced.
-- Decompression and compression must use the same dictionary.
-- Otherwise wrong decompressed data could be produced without generating any
-- error.
-- @return [string/nil] If the decompression succeeds, return the decompressed
-- data. If the decompression fails, return nil. You should check if this return
-- value is non-nil to know if the decompression succeeds.
-- @return [integer] If the decompression succeeds, return the number of
-- unprocessed bytes in the input compressed data. This return value is a
-- positive integer if the input data is a valid compressed data appended by an
-- arbitary non-empty string. This return value is 0 if the input data does not
-- contain any extra bytes.<br>
-- If the decompression fails (The first return value of this function is nil),
-- this return value is undefined.
-- @see LibDeflate.compressZlibWithDict
function LibDeflate.decompressZlibWithDict(str: string, dictionary: Dictionary): (string?, number?)
    local arg_valid, arg_err = isValidArguments(str, true, dictionary)
    if not arg_valid then
        error('Usage: LibDeflate.decompressZlibWithDict(str, dictionary): ' .. arg_err :: string, 2)
    end
    return decompressZlibInternal(str, dictionary)
end

-- Calculate the huffman code of fixed block
do
    _fix_block_literal_huffman_bitlen = {}
    for sym = 0, 143 do
        _fix_block_literal_huffman_bitlen[sym] = 8
    end
    for sym = 144, 255 do
        _fix_block_literal_huffman_bitlen[sym] = 9
    end
    for sym = 256, 279 do
        _fix_block_literal_huffman_bitlen[sym] = 7
    end
    for sym = 280, 287 do
        _fix_block_literal_huffman_bitlen[sym] = 8
    end

    _fix_block_dist_huffman_bitlen = {}
    for dist = 0, 31 do
        _fix_block_dist_huffman_bitlen[dist] = 5
    end
    local status, bitlen_count, deflate_code =
        getHuffmanForDecode(_fix_block_literal_huffman_bitlen, 287, 9)
    -- deviation: re-cast to satisfy type checker
    _fix_block_literal_huffman_bitlen_count = bitlen_count :: { number }
    _fix_block_literal_huffman_to_deflate_code = deflate_code :: { number }

    if _G.DEV then
        -- selene: allow(incorrect_standard_library_use)
        assert(status == 0)
    end
    local newStatus, new_bitlen_count, new_deflate_code =
        getHuffmanForDecode(_fix_block_dist_huffman_bitlen, 31, 5)
    status = newStatus
    -- deviation: re-cast to satisfy type checker
    _fix_block_dist_huffman_bitlen_count = new_bitlen_count :: { number }
    _fix_block_dist_huffman_to_deflate_code = new_deflate_code :: { number }

    if _G.DEV then
        -- selene: allow(incorrect_standard_library_use)
        assert(status == 0)
    end

    _fix_block_literal_huffman_code = getHuffmanCodeFromBitlen(
        _fix_block_literal_huffman_bitlen_count,
        _fix_block_literal_huffman_bitlen,
        287,
        9
    )
    _fix_block_dist_huffman_code = getHuffmanCodeFromBitlen(
        _fix_block_dist_huffman_bitlen_count,
        _fix_block_dist_huffman_bitlen,
        31,
        5
    )
end

return LibDeflate
