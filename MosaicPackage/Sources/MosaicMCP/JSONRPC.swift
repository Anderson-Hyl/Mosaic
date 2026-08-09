import Foundation

/// A JSON-RPC 2.0 request id. The spec allows strings and numbers; both
/// arrive in practice, and a response must echo the exact shape it received.
public enum JSONRPCID: Equatable, Sendable, Codable {
  case number(Int)
  case string(String)

  public init(from decoder: Decoder) throws {
    let container = try decoder.singleValueContainer()
    if let number = try? container.decode(Int.self) {
      self = .number(number)
    } else if let number = try? container.decode(Double.self), let exact = Int(exactly: number) {
      self = .number(exact)
    } else if let string = try? container.decode(String.self) {
      self = .string(string)
    } else {
      throw DecodingError.dataCorruptedError(
        in: container,
        debugDescription: "JSON-RPC id must be a string or a number"
      )
    }
  }

  public func encode(to encoder: Encoder) throws {
    var container = encoder.singleValueContainer()
    switch self {
    case let .number(value): try container.encode(value)
    case let .string(value): try container.encode(value)
    }
  }
}

public struct JSONRPCRequest: Decodable, Sendable {
  public var jsonrpc: String
  /// Absent for notifications, which must never be answered.
  public var id: JSONRPCID?
  public var method: String
  public var params: JSONValue?

  public var isNotification: Bool { id == nil }
}

public struct JSONRPCErrorObject: Codable, Equatable, Sendable {
  public var code: Int
  public var message: String
  public var data: JSONValue?

  public init(code: Int, message: String, data: JSONValue? = nil) {
    self.code = code
    self.message = message
    self.data = data
  }

  public static let parseError = Self(code: -32700, message: "Parse error")

  public static func methodNotFound(_ method: String) -> Self {
    Self(code: -32601, message: "Method not found: \(method)")
  }

  public static func invalidParams(_ message: String) -> Self {
    Self(code: -32602, message: message)
  }

  public static func internalError(_ message: String) -> Self {
    Self(code: -32603, message: message)
  }
}

/// A response ready for the wire. `result` and `error` are mutually
/// exclusive; a nil id encodes as JSON null, which is what a parse error —
/// where the request id never became known — must carry.
public struct JSONRPCResponse: Encodable, Sendable {
  public var id: JSONRPCID?
  public var result: JSONValue?
  public var error: JSONRPCErrorObject?

  public static func result(_ value: JSONValue, id: JSONRPCID?) -> Self {
    Self(id: id, result: value, error: nil)
  }

  public static func failure(_ error: JSONRPCErrorObject, id: JSONRPCID?) -> Self {
    Self(id: id, result: nil, error: error)
  }

  private enum CodingKeys: String, CodingKey {
    case jsonrpc, id, result, error
  }

  public func encode(to encoder: Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encode("2.0", forKey: .jsonrpc)
    if let id {
      try container.encode(id, forKey: .id)
    } else {
      try container.encodeNil(forKey: .id)
    }
    if let error {
      try container.encode(error, forKey: .error)
    } else {
      try container.encode(result ?? .null, forKey: .result)
    }
  }

  public func encodedString() -> String {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    guard let data = try? encoder.encode(self) else {
      return #"{"jsonrpc":"2.0","id":null,"error":{"code":-32603,"message":"Encoding failed"}}"#
    }
    return String(decoding: data, as: UTF8.self)
  }
}
