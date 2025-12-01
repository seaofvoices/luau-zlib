local compressionLevelConfigs = require('../CompressionLevels')

-- Check if the dictionary is valid.
-- @param dictionary The preset dictionary for compression and decompression.
-- @return true if valid, false if not valid.
-- @return if not valid, the error message.
local function isValidDictionary(dictionary: any?): (boolean, string?)
    if type(dictionary) ~= 'table' then
        return false, `'dictionary' - table expected got '{type(dictionary)}'.`
    end
    if
        type(dictionary.adler32) ~= 'number'
        or type(dictionary.string_table) ~= 'table'
        or type(dictionary.strlen) ~= 'number'
        or dictionary.strlen <= 0
        or dictionary.strlen > 32768
        or dictionary.strlen ~= #dictionary.string_table
        or type(dictionary.hash_tables) ~= 'table'
    then
        return false, "'dictionary' - corrupted dictionary."
    end
    return true, ''
end

-- Check if the compression/decompression arguments is valid
-- @param str The input string.
-- @param check_dictionary if true, check if dictionary is valid.
-- @param dictionary The preset dictionary for compression and decompression.
-- @param check_configs if true, check if config is valid.
-- @param configs The compression configuration table
-- @return true if valid, false if not valid.
-- @return if not valid, the error message.
local function isValidArguments(
    str: string,
    check_dictionary: boolean?,
    dictionary: any?,
    check_configs: boolean?,
    configs: any?
): (boolean, string?)
    if type(str) ~= 'string' then
        return false, `'str' - string expected got '{type(str)}'.`
    end
    if check_dictionary then
        local dict_valid, dict_err = isValidDictionary(dictionary)
        if not dict_valid then
            return false, dict_err
        end
    end
    if check_configs then
        local type_configs = type(configs)
        if type_configs ~= 'nil' and type_configs ~= 'table' then
            return false, `'configs' - nil or table expected got '{type(configs)}'.`
        end
        if type_configs == 'table' then
            for k, v: any in pairs(configs :: any) do
                if k ~= 'level' and k ~= 'strategy' then
                    return false, `'configs' - unsupported table key in the configs: '{k}`
                elseif k == 'level' and not compressionLevelConfigs[v] then
                    return false, `'configs' - unsupported 'level': {v}.`
                elseif
                    k == 'strategy'
                    and v ~= 'fixed'
                    and v ~= 'huffman_only'
                    and v ~= 'dynamic'
                then
                    -- random_block_type is for testing purpose
                    return false, `'configs' - unsupported 'strategy': '{v}'.`
                end
            end
        end
    end
    return true, ''
end

return isValidArguments
