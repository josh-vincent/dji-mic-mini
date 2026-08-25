#!/usr/bin/env swift

import CryptoKit
import Foundation

let arguments = CommandLine.arguments
guard arguments.count == 2 || (arguments.count == 3 && arguments[1] == "--public-from-private") else {
    FileHandle.standardError.write(Data("Usage: generate-sparkle-key.swift [--public-from-private] <private-key-path>\n".utf8))
    exit(64)
}

let privateKeyURL = URL(fileURLWithPath: arguments.last!).standardizedFileURL
let fileManager = FileManager.default

if arguments.count == 3 {
    let encodedSeed = try Data(contentsOf: privateKeyURL)
    guard
        let privateSeed = Data(base64Encoded: encodedSeed, options: .ignoreUnknownCharacters),
        privateSeed.count == 32
    else {
        FileHandle.standardError.write(Data("Invalid Sparkle Ed25519 private seed file.\n".utf8))
        exit(65)
    }
    let privateKey = try Curve25519.Signing.PrivateKey(rawRepresentation: privateSeed)
    print(privateKey.publicKey.rawRepresentation.base64EncodedString())
    exit(0)
}

guard !fileManager.fileExists(atPath: privateKeyURL.path) else {
    FileHandle.standardError.write(Data("Refusing to overwrite existing key: \(privateKeyURL.path)\n".utf8))
    exit(73)
}

try fileManager.createDirectory(
    at: privateKeyURL.deletingLastPathComponent(),
    withIntermediateDirectories: true,
    attributes: [.posixPermissions: 0o700]
)

let privateKey = Curve25519.Signing.PrivateKey()
let privateSeed = privateKey.rawRepresentation.base64EncodedData()
try privateSeed.write(to: privateKeyURL, options: [.atomic])
try fileManager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: privateKeyURL.path)

print(privateKey.publicKey.rawRepresentation.base64EncodedString())
