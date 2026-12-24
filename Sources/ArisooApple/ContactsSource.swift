import Contacts
import Foundation

/// Authorization state mapped from `CNAuthorizationStatus` for graceful TCC handling.
public enum ContactsAuthorizationState: String, Sendable, Equatable {
  case authorized
  case notDetermined = "not_determined"
  case denied
  case restricted
}

/// Outcome of a read-only Contacts lookup.
public struct ContactsLookupResult: Sendable, Equatable {
  public let state: ContactsAuthorizationState
  public let records: [IdentityRecord]
  public let message: String?

  public init(
    state: ContactsAuthorizationState,
    records: [IdentityRecord] = [],
    message: String? = nil
  ) {
    self.state = state
    self.records = records
    self.message = message
  }
}

/// Read-only `CNContactStore` lookup provider for `dim.identities` resolution.
public protocol ContactsProviding: Sendable {
  func authorizationState() -> ContactsAuthorizationState
  func fetchContacts(matching query: String?, limit: Int) throws -> [IdentityRecord]
}

/// Default live implementation backed by Apple's public `Contacts` framework.
public struct SystemContactsProvider: ContactsProviding {
  public init() {}

  public func authorizationState() -> ContactsAuthorizationState {
    switch CNContactStore.authorizationStatus(for: .contacts) {
    case .authorized:
      return .authorized
    case .notDetermined:
      return .notDetermined
    case .denied:
      return .denied
    case .restricted:
      return .restricted
    @unknown default:
      return .denied
    }
  }

  public func fetchContacts(matching query: String?, limit: Int) throws -> [IdentityRecord] {
    let store = CNContactStore()
    let keys: [CNKeyDescriptor] = [
      CNContactIdentifierKey as CNKeyDescriptor,
      CNContactGivenNameKey as CNKeyDescriptor,
      CNContactFamilyNameKey as CNKeyDescriptor,
      CNContactOrganizationNameKey as CNKeyDescriptor,
      CNContactEmailAddressesKey as CNKeyDescriptor,
      CNContactPhoneNumbersKey as CNKeyDescriptor,
    ]

    let clampedLimit = max(1, min(limit, 1_000))
    let trimmed = query?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    var records: [IdentityRecord] = []

    if !trimmed.isEmpty {
      let predicate = CNContact.predicateForContacts(matchingName: trimmed)
      let matches = try store.unifiedContacts(matching: predicate, keysToFetch: keys)
      records = matches.prefix(clampedLimit).map(Self.mapContact)
      if records.isEmpty {
        // Fall back to email/phone matching across bounded enumeration.
        let lower = trimmed.lowercased()
        let request = CNContactFetchRequest(keysToFetch: keys)
        try store.enumerateContacts(with: request) { contact, stop in
          let record = Self.mapContact(contact)
          let emailMatch = record.emails.contains { $0.lowercased().contains(lower) }
          let phoneMatch = record.phones.contains { $0.contains(trimmed) }
          if emailMatch || phoneMatch {
            records.append(record)
          }
          if records.count >= clampedLimit {
            stop.pointee = true
          }
        }
      }
      return records
    }

    let request = CNContactFetchRequest(keysToFetch: keys)
    try store.enumerateContacts(with: request) { contact, stop in
      records.append(Self.mapContact(contact))
      if records.count >= clampedLimit {
        stop.pointee = true
      }
    }
    return records
  }

  private static func mapContact(_ contact: CNContact) -> IdentityRecord {
    let nameParts = [contact.givenName, contact.familyName]
      .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
      .filter { !$0.isEmpty }
    let organization = contact.organizationName.trimmingCharacters(in: .whitespacesAndNewlines)
    let displayName = nameParts.isEmpty ? organization : nameParts.joined(separator: " ")
    let emails = contact.emailAddresses.map { ($0.value as String).lowercased() }
    let phones = contact.phoneNumbers.map { $0.value.stringValue }
    return IdentityRecord(
      identifier: contact.identifier,
      displayName: displayName,
      emails: Array(Set(emails)).sorted(),
      phones: Array(Set(phones)).sorted(),
      organization: organization.isEmpty ? nil : organization
    )
  }
}

/// Read-only Contacts lookup facade with graceful TCC denial handling.
public struct ContactsSource: Sendable {
  private let provider: any ContactsProviding

  public init(provider: any ContactsProviding = SystemContactsProvider()) {
    self.provider = provider
  }

  /// Resolves canonical name, email, and phone aliases without mutating Contacts.
  public func lookup(query: String? = nil, limit: Int = 50) -> ContactsLookupResult {
    let state = provider.authorizationState()
    switch state {
    case .authorized:
      break
    case .denied:
      return ContactsLookupResult(
        state: .denied,
        message: "Contacts permission denied by macOS TCC."
      )
    case .restricted:
      return ContactsLookupResult(
        state: .restricted,
        message: "Contacts access is restricted on this system."
      )
    case .notDetermined:
      return ContactsLookupResult(
        state: .notDetermined,
        message: "Contacts permission has not been granted yet."
      )
    }

    do {
      let records = try provider.fetchContacts(matching: query, limit: limit)
      return ContactsLookupResult(state: .authorized, records: records)
    } catch {
      return ContactsLookupResult(
        state: .denied,
        message: "Contacts lookup unavailable: \(error.localizedDescription)"
      )
    }
  }
}
