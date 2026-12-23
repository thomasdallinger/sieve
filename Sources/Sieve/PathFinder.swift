import AppKit
import SieveCore

/// Turns a description typed in the command bar into places on disk. Results from the built-in rules and word
/// list come first (while typing); once the local model has answered, its extra words refine them.
final class PathFinder {
    struct State {
        var matches: [Description.Match] = []
        var thinking = false
        /// Why the model isn't helping, when it isn't.
        var note: String?
    }

    private let indexes: () -> IndexManager
    private let model: LocalModel
    private let queue = DispatchQueue(label: "sieve.finder", qos: .userInitiated)
    private var generation = 0
    private var task: Task<Void, Never>?

    init(indexes: @escaping () -> IndexManager, model: LocalModel) {
        self.indexes = indexes
        self.model = model
    }

    func cancel() {
        generation += 1
        task?.cancel()
    }

    func find(_ text: String, update: @escaping (State) -> Void) {
        cancel()
        let gen = generation
        let description = Description(text)
        let phrase = description.phrase
        let useModel = Preferences.shared.aiEnabled && phrase.count >= 3
        task = Task { @MainActor [weak self, model] in
            // A short pause, so fast typing doesn't search for every letter.
            try? await Task.sleep(nanoseconds: 80_000_000)
            guard let self, self.generation == gen else { return }
            let first = await self.search(description)
            guard self.generation == gen else { return }
            update(State(matches: first, thinking: useModel))
            guard useModel else { return }
            try? await Task.sleep(nanoseconds: 260_000_000)
            guard self.generation == gen else { return }
            do {
                var refined = description
                refined.suggested = try await model.expand(phrase)
                let matches = await self.search(refined)
                guard self.generation == gen else { return }
                update(State(matches: matches))
            } catch {
                guard self.generation == gen, !Task.isCancelled else { return }
                update(State(matches: first, note: "local model offline, using the built-in word list"))
            }
        }
    }

    private func search(_ description: Description) async -> [Description.Match] {
        let index = indexes().main
        return await withCheckedContinuation { done in
            queue.async { done.resume(returning: description.matches(in: index, limit: 8)) }
        }
    }
}
