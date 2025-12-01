local jestGlobals = require('@pkg/@jsdotlua/jest-globals')

local zlib = require('../zlib')

local expect = jestGlobals.expect
local it = jestGlobals.it
local describe = jestGlobals.describe

local inputs: { [string]: string } = {
    ['hello-world'] = 'hello world!',
    ['64k'] = require('./data/64k'),
    ['64kminus1'] = require('./data/64kminus1'),
    ['alder32Test'] = require('./data/alder32Test'),
    ['alder32Test2'] = require('./data/alder32Test2'),
    ['smalltest'] = require('./data/smalltest'),

    ['10x10y'] = require('./data/3rdparty/10x10y'),
    ['random-chunks'] = require('./data/3rdparty/random_chunks'),
}

local strategies: { zlib.CompressionStrategy } = {
    'fixed',
    'dynamic',
    'huffman_only',
}

type CompressionFns = {
    compress: (string, zlib.CompressionConfig?) -> string?,
    decompress: (string) -> string?,
}

local compressions: { [string]: CompressionFns } = {
    deflate = { compress = zlib.compressDeflate, decompress = zlib.decompressDeflate },
    zlib = { compress = zlib.compressZlib, decompress = zlib.decompressZlib },
}

for inputName, input in inputs do
    for _, strategy: zlib.CompressionStrategy in strategies do
        for compressionName, fns in compressions do
            describe(
                `using input '{inputName}' and {compressionName} with strategy '{strategy}'`,
                function()
                    for level = 1, 9 do
                        it(`compresses and decompresses at level {level}`, function()
                            local compressed =
                                fns.compress(input, { level = level, strategy = strategy })

                            expect(compressed).toBeDefined()

                            local decompressed = fns.decompress(compressed :: string)

                            expect(decompressed).toEqual(input)
                        end)
                    end
                end
            )
        end
    end
end
