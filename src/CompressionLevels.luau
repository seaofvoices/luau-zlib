--[[
    key of the configuration table is the compression level,
    and its value stores the compression setting.
    These numbers come from zlib source code.

    Higher compression level usually means better compression.
    (Because LibDeflate uses a simplified version of zlib algorithm,
    there is no guarantee that higher compression level does not create
    bigger file than lower level, but I can say it's 99% likely)

    Be careful with the high compression level. This is a pure lua
    implementation compressor/decompressor, which is significant slower than
    a C/C++ equivalant compressor/decompressor. Very high compression level
    costs significant more CPU time, and usually compression size won't be
    significant smaller when you increase compression level by 1, when the
    level is already very high. Benchmark yourself if you can afford it.

    See also https://github.com/madler/zlib/blob/master/doc/algorithm.txt,
    https://github.com/madler/zlib/blob/master/deflate.c for more information.

    The meaning of each field:
    @field 1 use_lazy_evaluation:
        true/false. Whether the program uses lazy evaluation.
        See what is "lazy evaluation" in the link above.
        lazy_evaluation improves ratio, but relatively slow.
    @field 2 good_prev_length:
        Only effective if lazy is set, Only use 1/4 of max_chain,
        if prev length of lazy match is above this.
    @field 3 max_insert_length/max_lazy_match:
        If not using lazy evaluation,
        insert new strings in the hash table only if the match length is not
        greater than this length.
        If using lazy evaluation, only continue lazy evaluation,
        if previous match length is strictly smaller than this value.
    @field 4 nice_length:
        Number. Don't continue to go down the hash chain,
        if match length is above this.
    @field 5 max_chain:
        Number. The maximum number of hash chains we look.
  --]]
local compressionLevelConfigs: { { boolean | number? } } = {
    [0] = { false, nil, 0, 0, 0 }, -- level 0, no compression
    [1] = { false, nil, 4, 8, 4 }, -- level 1, similar to zlib level 1
    [2] = { false, nil, 5, 18, 8 }, -- level 2, similar to zlib level 2
    [3] = { false, nil, 6, 32, 32 }, -- level 3, similar to zlib level 3
    [4] = { true, 4, 4, 16, 16 }, -- level 4, similar to zlib level 4
    [5] = { true, 8, 16, 32, 32 }, -- level 5, similar to zlib level 5
    [6] = { true, 8, 16, 128, 128 }, -- level 6, similar to zlib level 6
    [7] = { true, 8, 32, 128, 256 }, -- (SLOW) level 7, similar to zlib level 7
    [8] = { true, 32, 128, 258, 1024 }, -- (SLOW) level 8,similar to zlib level 8
    [9] = { true, 32, 258, 258, 4096 },
    -- (VERY SLOW) level 9, similar to zlib level 9
}

return compressionLevelConfigs
