-- Load the string into a table, in order to speed up LZ77.
-- Loop unrolled 16 times to speed this function up.
-- @param str The string to be loaded.
-- @param t The load destination
-- @param start str[index] will be the first character to be loaded.
-- @param end str[index] will be the last character to be loaded
-- @param offset str[index] will be loaded into t[index-offset]
-- @return t
local function loadStringToTable(
    str: string,
    t: { number },
    start: number,
    stop: number,
    offset: number
): { number }
    local i = start - offset
    while i <= stop - 15 - offset do
        t[i], t[i + 1], t[i + 2], t[i + 3], t[i + 4], t[i + 5], t[i + 6], t[i + 7], t[i + 8], t[i + 9], t[i + 10], t[i + 11], t[i + 12], t[i + 13], t[i + 14], t[i + 15] =
            string.byte(str, i + offset, i + 15 + offset)
        i = i + 16
    end
    while i <= stop - offset do
        t[i] = string.byte(str, i + offset, i + offset)
        i = i + 1
    end
    return t
end

return loadStringToTable
