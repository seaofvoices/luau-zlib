<div align="center">

[![checks](https://github.com/seaofvoices/luau-zlib/actions/workflows/test.yml/badge.svg)](https://github.com/seaofvoices/luau-zlib/actions/workflows/test.yml)
![version](https://img.shields.io/github/package-json/v/seaofvoices/luau-zlib)
[![GitHub top language](https://img.shields.io/github/languages/top/seaofvoices/luau-zlib)](https://github.com/luau-lang/luau)
![license](https://img.shields.io/npm/l/luau-zlib)
![npm](https://img.shields.io/npm/dt/luau-zlib)

[![ko-fi](https://ko-fi.com/img/githubbutton_sm.svg)](https://ko-fi.com/seaofvoices)

</div>

# luau-zlib

A Luau library to compress and decompress strings using the deflate/zlib format.

The implementation was forked from the [SafeteeWoW/LibDeflate](https://github.com/SafeteeWoW/LibDeflate) project.

## Content

- Deflate Functions
  - [`compressDeflate`](#compressdeflate)
  - [`decompressDeflate`](#decompressdeflate)
  - [`compressDeflateWithDict`](#compressdeflatewithdict)
  - [`decompressDeflateWithDict`](#decompressdeflatewithdict)
- Zlib Functions
  - [`compressZlib`](#compresszlib)
  - [`decompressZlib`](#decompresszlib)
  - [`compressZlibWithDict`](#compresszlibwithdict)
  - [`decompressZlibWithDict`](#decompresszlibwithdict)
- Utility Functions
  - [`calculateAdler32`](#calculateadler32)
  - [`createDictionary`](#createdictionary)
- Types
  - [`CompressionConfig`](#compressionconfig)
  - [`CompressionStrategy`](#compressionstrategy)
  - [`Dictionary`](#dictionary)

### `compressDeflate`

```luau
compressDeflate(str: string, configs: CompressionConfig?): (string?, number)
```

Compresses a string using the deflate format.

### `decompressDeflate`

```luau
decompressDeflate(str: string): (string?, number?)
```

Decompresses a deflate-compressed string.

### `compressDeflateWithDict`

```luau
compressDeflateWithDict(str: string, dictionary: Dictionary, configs: CompressionConfig?): (string?, number)
```

Compresses a string using deflate with a custom dictionary.

### `decompressDeflateWithDict`

```luau
decompressDeflateWithDict(str: string, dictionary: Dictionary): (string?, number?)
```

Decompresses a deflate-compressed string using a custom dictionary.

### `compressZlib`

```luau
compressZlib(str: string, configs: CompressionConfig?): (string?, number)
```

Compresses a string using the zlib format.

### `decompressZlib`

```luau
decompressZlib(str: string): (string?, number?)
```

Decompresses a zlib-compressed string.

### `compressZlibWithDict`

```luau
compressZlibWithDict(str: string, dictionary: Dictionary, configs: CompressionConfig?): (string?, number)
```

Compresses a string using zlib with a custom dictionary.

### `decompressZlibWithDict`

```luau
decompressZlibWithDict(str: string, dictionary: Dictionary): (string?, number?)
```

Decompresses a zlib-compressed string using a custom dictionary.

### `calculateAdler32`

```luau
calculateAdler32(str: string): number
```

Calculates the Adler-32 checksum of a string.

### `createDictionary`

```luau
createDictionary(str: string, strlen: number, adler32: number): Dictionary
```

Creates a compression dictionary from sample data.

### Types

#### `CompressionConfig`

```luau
type CompressionConfig = {
    level: number,        -- Compression level from 0 to 9
    strategy: CompressionStrategy,
}
```

Configuration options for compression.

#### `CompressionStrategy`

```luau
type CompressionStrategy = 'fixed' | 'dynamic' | 'huffman_only'
```

Compression strategy enumeration.

#### `Dictionary`

```luau
type Dictionary = {
    adler32: number,
    hash_tables: { [number]: { number } },
    string_table: { number },
    strlen: number,
}
```

Dictionary type for custom compression dictionaries.

## Installation

Add `luau-zlib` in your dependencies:

```bash
yarn add luau-zlib
```

Or if you are using `npm`:

```bash
npm install luau-zlib
```

### Pre-built Assets

Versions of this library are also pre-built and linked to [GitHub releases](https://github.com/seaofvoices/luau-zlib/releases):

- `zlib.rbxm` or `zlib-dev.rbxm`: Roblox model file for Roblox Studio
- `zlib.luau` or `zlib-dev.luau`: is a single-file version of the library

## License

This project is available under the MIT license. See [LICENSE.txt](LICENSE.txt) for details.

## Other Lua Environments Support

If you would like to use this library on a Lua environment, where it is currently incompatible, open an issue (or comment on an existing one) to request the appropriate modifications.

This package follows the [Sea of Voices Package Standard](https://github.com/seaofvoices/luau-package-standard) and uses [darklua](https://github.com/seaofvoices/darklua) to process its code.
