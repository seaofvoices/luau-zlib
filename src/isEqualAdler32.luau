-- Compare adler32 checksum.
-- adler32 should be compared with a mod to avoid sign problem
-- 4072834167 (unsigned) is the same adler32 as -222133129
local function isEqualAdler32(actual: number, expected: number): boolean
    return (actual % 4294967296) == (expected % 4294967296)
end

return isEqualAdler32
