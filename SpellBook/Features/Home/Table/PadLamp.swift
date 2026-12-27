import SwiftUI

/// Tracks input outside observation. Crossing a boundary changes the pending task, never view state.
/// Only opening, closing and showing a name reach the views that draw the objects.
final class PadLamp {
    private var target: TableObject? = .today
    private var waiting: Task<Void, Never>?
    private var resting: TableObject = .today
    private var lastHover: CGPoint?
    private var touching = false
    private var active = false

    /// Resize, dropping something, returning to Home and resuming all find the same object again.
    func update(_ layout: SpellTable.Layout, active: Bool, light: TableLight) {
        self.active = active
        touching = false
        lastHover = nil
        waiting?.cancel()
        waiting = nil
        guard active else { return }
        let object = layout.place(of: resting)?.object ?? .today
        rest(on: object, layout: layout, light: light, reduceMotion: true)
    }

    func down(_ point: CGPoint, layout: SpellTable.Layout, light: TableLight, reduceMotion: Bool) {
        guard active else { return }
        touching = true
        follow(point, layout: layout, light: light, glide: !reduceMotion)
    }

    func drag(_ point: CGPoint, layout: SpellTable.Layout, light: TableLight) {
        guard active, touching else { return }
        follow(point, layout: layout, light: light, glide: false)
    }

    func hover(_ phase: HoverPhase, layout: SpellTable.Layout, light: TableLight, reduceMotion: Bool) {
        guard active, !touching else { return }
        switch phase {
        case .active(let point):
            guard point != lastHover else { return }
            lastHover = point
            follow(point, layout: layout, light: light, glide: false)
        case .ended:
            guard let point = lastHover else { return }
            lastHover = nil
            release(point, layout: layout, light: light, reduceMotion: reduceMotion)
        }
    }

    private func follow(_ point: CGPoint, layout: SpellTable.Layout, light: TableLight, glide: Bool) {
        withAnimation(glide ? .easeOut(duration: 0.25) : nil) { light.lamp.shine(layout, at: point) }
        select(layout.nearest(to: point, keeping: target), light: light)
    }

    func release(_ point: CGPoint, layout: SpellTable.Layout, light: TableLight, reduceMotion: Bool) {
        touching = false
        guard active, let object = layout.nearest(to: point, resting: true) else { return }
        rest(on: object, layout: layout, light: light, reduceMotion: reduceMotion)
    }

    func rest(on object: TableObject, layout: SpellTable.Layout, light: TableLight, reduceMotion: Bool) {
        guard active, let place = layout.place(of: object) else { return }
        resting = object
        touching = false
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.25)) {
            light.lamp.shine(layout, at: place.center)
        }
        select(object, light: light)
    }

    /// One cancellable wait per change of object. No polling while still or over empty table.
    private func select(_ object: TableObject?, light: TableLight) {
        guard target != object || (waiting == nil && light.named != object) else { return }
        waiting?.cancel()
        waiting = nil
        target = object
        if light.named != nil { light.named = nil }
        if light.awake != nil { light.awake = nil }
        guard let object else { return }
        waiting = Task { [weak self] in
            do {
                try await Task.sleep(for: .milliseconds(120))
                try Task.checkCancellation()
                light.awake = object
                try await Task.sleep(for: .milliseconds(100))
                try Task.checkCancellation()
                light.named = object
                self?.waiting = nil
            } catch { return }
        }
    }
}
