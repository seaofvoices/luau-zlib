local zlib = require('./zlib')

export type CompressionConfig = zlib.CompressionConfig
export type CompressionStrategy = zlib.CompressionStrategy
export type Dictionary = zlib.Dictionary

return {
    compressDeflate = zlib.compressDeflate,
    decompressDeflate = zlib.decompressDeflate,
    compressDeflateWithDict = zlib.compressDeflateWithDict,
    decompressDeflateWithDict = zlib.decompressDeflateWithDict,

    compressZlib = zlib.compressZlib,
    decompressZlib = zlib.decompressZlib,
    compressZlibWithDict = zlib.compressZlibWithDict,
    decompressZlibWithDict = zlib.decompressZlibWithDict,

    calculateAdler32 = zlib.adler32,
    createDictionary = zlib.createDictionary,
}
