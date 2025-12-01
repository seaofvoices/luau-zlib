local calculateAdler32 = require('./adler32')
local isEqualAdler32 = require('./isEqualAdler32')

local string_byte = string.byte

export type Dictionary = {
    adler32: number,
    hash_tables: { [number]: { number } },
    string_table: { number },
    strlen: number,
}

--- Create a preset dictionary.
--
-- This function is not fast, and the memory consumption of the produced
-- dictionary is about 50 times of the input string. Therefore, it is suggestted
-- to run this function only once in your program.
--
-- It is very important to know that if you do use a preset dictionary,
-- compressors and decompressors MUST USE THE SAME dictionary. That is,
-- dictionary must be created using the same string. If you update your program
-- with a new dictionary, people with the old version won't be able to transmit
-- data with people with the new version. Therefore, changing the dictionary
-- must be very careful.
--
-- The parameters "strlen" and "adler32" add a layer of verification to ensure
-- the parameter "str" is not modified unintentionally during the program
-- development.
--
-- @usage local dict_str = "1234567890"
--
-- -- print(dict_str:len(), LibDeflate.Adler32(dict_str))
-- -- Hardcode the print result below to verify it to avoid acciently
-- -- modification of 'str' during the program development.
-- -- string length: 10, Adler-32: 187433486,
-- -- Don't calculate string length and its Adler-32 at run-time.
--
-- local dict = LibDeflate.createDictionary(dict_str, 10, 187433486)
--
-- @param str [string] The string used as the preset dictionary. <br>
-- You should put stuffs that frequently appears in the dictionary
-- string and preferablely put more frequently appeared stuffs toward the end
-- of the string. <br>
-- Empty string and string longer than 32768 bytes are not allowed.
-- @param strlen [integer] The length of 'str'. Please pass in this parameter
-- as a hardcoded constant, in order to verify the content of 'str'. The value
-- of this parameter should be known before your program runs.
-- @param adler32 [integer] The Adler-32 checksum of 'str'. Please pass in this
-- parameter as a hardcoded constant, in order to verify the content of 'str'.
-- The value of this parameter should be known before your program runs.
-- @return  [table] The dictionary used for preset dictionary compression and
-- decompression.
-- @raise error if 'strlen' does not match the length of 'str',
-- or if 'adler32' does not match the Adler-32 checksum of 'str'.
local function createDictionary(str: string, strlen: number, adler32: number): Dictionary
    if type(str) ~= 'string' then
        error(

            'Usage: LibDeflate.createDictionary(str, strlen, adler32):'
                .. ` 'str' - string expected got '{type(str)}'.`,
            2
        )
    end
    if type(strlen) ~= 'number' then
        error(

            'Usage: LibDeflate.createDictionary(str, strlen, adler32):'
                .. ` 'strlen' - number expected got '{type(strlen)}'.`,
            2
        )
    end
    if type(adler32) ~= 'number' then
        error(

            'Usage: LibDeflate.createDictionary(str, strlen, adler32):'
                .. ` 'adler32' - number expected got '{type(adler32)}'.`,
            2
        )
    end
    if strlen ~= #str then
        error(
            (
                'Usage: LibDeflate.createDictionary(str, strlen, adler32):'
                .. " 'strlen' does not match the actual length of 'str'."
                .. " 'strlen': %u, '#str': %u ."
                .. " Please check if 'str' is modified unintentionally."
            ):format(strlen, #str)
        )
    end
    if strlen == 0 then
        error(

            'Usage: LibDeflate.createDictionary(str, strlen, adler32):'
                .. " 'str' - Empty string is not allowed.",
            2
        )
    end
    if strlen > 32768 then
        error(

            'Usage: LibDeflate.createDictionary(str, strlen, adler32):'
                .. " 'str' - string longer than 32768 bytes is not allowed."
                .. ` Got {strlen} bytes.`,
            2
        )
    end
    local actual_adler32 = calculateAdler32(str)
    if not isEqualAdler32(adler32, actual_adler32) then
        error(
            (
                'Usage: LibDeflate.createDictionary(str, strlen, adler32):'
                .. " 'adler32' does not match the actual adler32 of 'str'."
                .. " 'adler32': %u, 'Adler32(str)': %u ."
                .. " Please check if 'str' is modified unintentionally."
            ):format(adler32, actual_adler32)
        )
    end

    local dictionary = {
        adler32 = adler32,
        hash_tables = {},
        string_table = {},
        strlen = strlen,
    }
    local string_table = dictionary.string_table
    local hash_tables = dictionary.hash_tables
    string_table[1] = string_byte(str, 1, 1)
    string_table[2] = string_byte(str, 2, 2)
    if strlen >= 3 then
        local i = 1
        local hash = string_table[1] * 256 + string_table[2]
        while i <= strlen - 2 - 3 do
            local x1, x2, x3, x4 = string_byte(str, i + 2, i + 5)
            string_table[i + 2] = x1
            string_table[i + 3] = x2
            string_table[i + 4] = x3
            string_table[i + 5] = x4
            hash = (hash * 256 + x1) % 16777216
            local t = hash_tables[hash]
            if not t then
                t = {}
                hash_tables[hash] = t
            end
            t[#t + 1] = i - strlen
            i = i + 1
            hash = (hash * 256 + x2) % 16777216
            t = hash_tables[hash]
            if not t then
                t = {}
                hash_tables[hash] = t
            end
            t[#t + 1] = i - strlen
            i = i + 1
            hash = (hash * 256 + x3) % 16777216
            t = hash_tables[hash]
            if not t then
                t = {}
                hash_tables[hash] = t
            end
            t[#t + 1] = i - strlen
            i = i + 1
            hash = (hash * 256 + x4) % 16777216
            t = hash_tables[hash]
            if not t then
                t = {}
                hash_tables[hash] = t
            end
            t[#t + 1] = i - strlen
            i = i + 1
        end
        while i <= strlen - 2 do
            local x = string_byte(str, i + 2)
            string_table[i + 2] = x
            hash = (hash * 256 + x) % 16777216
            local t = hash_tables[hash]
            if not t then
                t = {}
                hash_tables[hash] = t
            end
            t[#t + 1] = i - strlen
            i = i + 1
        end
    end
    return dictionary
end

return createDictionary
