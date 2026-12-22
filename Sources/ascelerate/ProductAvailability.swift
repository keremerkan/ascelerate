import ASCKit
import ArgumentParser
import AscelerateCore
import Foundation

/// Shared driver for `iap availability` / `sub availability`. Fetches the current
/// availability via `fetchCurrent` (treating nil, a 404 or null data as "none set — inherits
/// the app's territories"), prints it in view mode, or computes the add/remove set math,
/// prints a change summary, confirms, and hands the final list to `post` for the
/// wholesale schedule replacement. `missingNote` is the view-mode message when
/// no availability is set. `--remove all` empties the list, which takes the product off sale
/// (App Store Connect's Remove from Sale), and `--remove-from-sale` is the same; `--add all`
/// adds the app's territories (`inherited`). `offSaleNote` says what stays on sale then.
func runProductAvailability(
  productID: String,
  missingNote: String,
  add: String?,
  remove: String?,
  removeFromSale: Bool,
  availableInNewTerritories: String?,
  verbose: Bool,
  fetchCurrent: () async throws -> (availableInNew: Bool?, territories: [String])?,
  inherited: (() async throws -> [String]?)? = nil,
  offSaleNote: (() async throws -> String?)? = nil,
  client: ASCClient,
  post: (_ availableInNew: Bool, _ territories: [String]) async throws -> Void
) async throws {
  if removeFromSale && remove != nil {
    throw ValidationError("--remove-from-sale is --remove all; use it without --remove.")
  }
  let remove = removeFromSale ? "all" : remove

  // Fetch current availability
  var currentAvailableInNew: Bool?
  var currentTerritories: [String] = []
  var hasAvailability = false
  do {
    if let current = try await fetchCurrent() {
      currentAvailableInNew = current.availableInNew
      currentTerritories = current.territories
      hasAvailability = true
    }
  } catch where ASCError.isNotFound(error) {
    // Only a 404 means "none of its own"; a list that fails to decode must not read as empty.
    hasAvailability = false
  }

  let isEditMode = add != nil || remove != nil || availableInNewTerritories != nil

  let newAvailableInNewFlag: Bool?
  if let s = availableInNewTerritories {
    guard let b = Bool(s.lowercased()) else {
      throw ValidationError("Invalid value for --available-in-new-territories. Use 'true' or 'false'.")
    }
    newAvailableInNewFlag = b
  } else {
    newAvailableInNewFlag = nil
  }

  if !isEditMode {
    // View mode
    print("Product ID: \(productID)")
    if !hasAvailability {
      print(yellow("⚠ \(missingNote)"))
      return
    }
    print("Available in new territories: \(currentAvailableInNew == true ? "Yes" : currentAvailableInNew == false ? "No" : "—")")
    print()
    let sorted = currentTerritories.sorted()
    if sorted.isEmpty {
      print(yellow("Not for sale in any territory."))
      return
    }
    print("Available (\(sorted.count)):")
    printAvailabilityTerritories(sorted, verbose: verbose)
    return
  }

  // Edit mode — compute the new territory list
  func codes(_ list: String?) -> Set<String> {
    Set((list ?? "").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces).uppercased() }.filter { !$0.isEmpty })
  }
  var addCodes = codes(add)
  var removeCodes = codes(remove)
  let addsAll = addCodes.contains("ALL")
  let removesAll = removeCodes.contains("ALL")
  if (addsAll && addCodes.count > 1) || (removesAll && (removeCodes.count > 1 || !addCodes.isEmpty)) || (addsAll && !removeCodes.isEmpty) {
    throw ValidationError("'all' stands on its own: use --remove all (or --remove-from-sale) or --add all without other territory codes.")
  }

  let overlap = addCodes.intersection(removeCodes)
  if !overlap.isEmpty {
    throw ValidationError("Territory codes in both --add and --remove: \(overlap.sorted().joined(separator: ", "))")
  }

  // A mistyped code would otherwise leave its territory as it is without a word.
  let named = addCodes.union(removeCodes).subtracting(["ALL"])
  if !named.isEmpty {
    let unknown = named.subtracting(try await AppPricing.currencies(client: client).keys)
    guard unknown.isEmpty else {
      throw ValidationError("Unknown territory codes: \(unknown.sorted().joined(separator: ", "))")
    }
  }

  if addsAll {
    guard let inherited else {
      throw ValidationError("--add all isn't available for the monthly plan. List its territories with --add.")
    }
    guard let appTerritories = try await inherited(), !appTerritories.isEmpty else {
      throw ValidationError("The app's availability couldn't be read. List the territories with --add.")
    }
    addCodes = Set(appTerritories)
  }

  // A product without availability of its own is sold where the app is: --add and --remove start
  // from there, or the product would be left on sale in the added territories alone.
  if !hasAvailability, let inherited {
    guard let appTerritories = try await inherited(), !appTerritories.isEmpty else {
      throw ValidationError(
        "\(productID) follows the app's availability, which couldn't be read. Set the app's availability first, or list every territory with --add.")
    }
    currentTerritories = appTerritories
    print("\(productID) has no availability of its own; starting from the app's \(appTerritories.count) territories.")
  }

  if removesAll { removeCodes = Set(currentTerritories) }

  var newTerritories = Set(currentTerritories)
  newTerritories.formUnion(addCodes)
  newTerritories.subtract(removeCodes)

  // A product taken off sale isn't sold in the territories Apple adds later either.
  let effectiveAvailableInNew = newAvailableInNewFlag ?? (removesAll ? false : currentAvailableInNew ?? true)
  let finalList = newTerritories.sorted()

  // Off sale only when asked for by name, not by removing the last territories one by one.
  if finalList.isEmpty && !removesAll && !currentTerritories.isEmpty {
    throw ValidationError("This would leave no available territories. Use --remove all to take \(productID) off sale.")
  }

  // Without availability and nothing to follow (the monthly plan), an empty list would make one
  // that can't be deleted again.
  if finalList.isEmpty && !hasAvailability && inherited == nil {
    throw ValidationError("\(productID) isn't offered. List its territories with --add.")
  }

  // Summary
  print("Product ID: \(productID)")
  print("Available in new territories: \(effectiveAvailableInNew ? "Yes" : "No")")
  let addedCodes = addCodes.subtracting(currentTerritories).sorted()
  let removedCodes = removeCodes.intersection(currentTerritories).sorted()
  if !addedCodes.isEmpty {
    print("Adding:    \(addedCodes.joined(separator: ", "))")
  }
  if !removedCodes.isEmpty {
    print("Removing:  \(removesAll ? "all \(removedCodes.count) territories: " : "")\(removedCodes.joined(separator: ", "))")
  }
  if addedCodes.isEmpty && removedCodes.isEmpty && newAvailableInNewFlag == nil
    && (!removesAll || !hasAvailability || currentAvailableInNew == false) {
    print("No changes.")
    return
  }
  print("New total available: \(finalList.count) territor\(finalList.count == 1 ? "y" : "ies")")
  if removesAll {
    // The way back to today's list, which can't be read once it's replaced: "all" only when it is
    // the app's own.
    var hint = ""
    if !currentTerritories.isEmpty {
      let inNew = currentAvailableInNew ?? true
      let appTerritories = try? await inherited?()
      let isAppList = appTerritories.map { Set($0) == Set(currentTerritories) } ?? false
      hint = " To sell it again as it is now: \(inherited == nil ? "--plan monthly " : "")"
        + "--add \(isAppList ? "all" : currentTerritories.sorted().joined(separator: ",")) --available-in-new-territories \(inNew)"
    }
    print(yellow("This takes \(productID) off sale.") + hint)
    // Only a remark: a read that fails doesn't stop the change.
    if let note = try? await offSaleNote?() { print(yellow("Note:") + " \(note)") }
  }
  print()

  guard confirm("Apply this availability? [y/N] ") else {
    cancelled()
    return
  }

  try await post(effectiveAvailableInNew, finalList)

  print()
  success("Updated", "availability for \(productID) (\(finalList.count) territories).")
}

private func printAvailabilityTerritories(_ codes: [String], verbose: Bool) {
  if verbose {
    let en = Locale(identifier: "en")
    for code in codes {
      let name = en.localizedString(forRegionCode: code) ?? code
      print("  \(code)  \(name)")
    }
  } else {
    for i in stride(from: 0, to: codes.count, by: 10) {
      let end = min(i + 10, codes.count)
      let row = codes[i..<end].joined(separator: "  ")
      print("  \(row)")
    }
  }
}
