-- Converts i to 2^i, (0<=i<=32)
-- This is used to implement bit left shift and bit right shift.
-- "x >> y" in C:   "(x-x%_pow2[y])/_pow2[y]" in Lua
-- "x << y" in C:   "x*_pow2[y]" in Lua
local _pow2 = {}

do
    local pow = 1
    for i = 0, 32 do
        _pow2[i] = pow
        pow = pow * 2
    end
end

-- Get the size of store block without writing any bits into the writer.
-- @param block_start The start index of the origin input string
-- @param block_end The end index of the origin input string
-- @param Total bit lens had been written into the compressed result before,
-- because store block needs to shift to byte boundary.
-- @return the bit length of the fixed block
local function getStoreBlockSize(
    block_start: number,
    block_end: number,
    total_bitlen: number
): number
    if _G.DEV then
        -- selene: allow(incorrect_standard_library_use)
        assert(block_end - block_start + 1 <= 65535)
    end
    local block_bitlen = 3
    total_bitlen = total_bitlen + 3
    local padding_bitlen = (8 - total_bitlen % 8) % 8
    block_bitlen = block_bitlen + padding_bitlen
    block_bitlen = block_bitlen + 32
    block_bitlen = block_bitlen + (block_end - block_start + 1) * 8
    return block_bitlen
end

-- Write the store block.
-- @param ... lots of stuffs
-- @return nil
local function compressStoreBlock(
    writeBits,
    writeString,
    is_last_block: boolean,
    str: string,
    block_start: number,
    block_end: number,
    total_bitlen: number
)
    if _G.DEV then
        -- selene: allow(incorrect_standard_library_use)
        assert(block_end - block_start + 1 <= 65535)
    end
    writeBits(is_last_block and 1 or 0, 1) -- Last block identifer.
    writeBits(0, 2) -- Store block identifier.
    total_bitlen = total_bitlen + 3
    local padding_bitlen = (8 - total_bitlen % 8) % 8
    if padding_bitlen > 0 then
        writeBits(_pow2[padding_bitlen] - 1, padding_bitlen)
    end
    local size = block_end - block_start + 1
    writeBits(size, 16)

    -- Write size's one's complement
    local comp = (255 - size % 256) + (255 - (size - size % 256) / 256) * 256
    writeBits(comp, 16)

    writeString(str:sub(block_start, block_end))
end

return {
    getStoreBlockSize = getStoreBlockSize,
    compressStoreBlock = compressStoreBlock,
}
