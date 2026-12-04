import Foundation

/// The bundle that holds OptiKit's string catalog.
///
/// OptiInterface's wording helpers that run off the main actor (widgets,
/// timeline providers) look their sentences up here: this module has no
/// default actor isolation, so its resource bundle can be read from any
/// thread.
public enum OptiKitResources {
    public static var bundle: Bundle { .module }
}
