import AppKit
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

struct RecipePhotoStrip: View {
    @Environment(LocalStore.self) private var store
    @Binding var photos: [RecipePhoto]
    var primary: Binding<UUID?>?
    @State private var viewing: RecipePhoto?
    @State private var cropping: RecipePhoto?
    @State private var targeted = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Button("Add photos", systemImage: "photo.badge.plus") { open() }
                Text("Drop JPG, PNG or HEIC photos here").foregroundStyle(.secondary)
            }
            if !photos.isEmpty {
                ScrollView(.horizontal) {
                    HStack(alignment: .top) {
                        ForEach(photos) { photo in
                            VStack(spacing: 4) {
                                Button { viewing = photo } label: { RecipeImage(photo: photo, size: 86) }
                                    .buttonStyle(.plain).accessibilityLabel("View full-size photo")
                                if primary != nil, (primary?.wrappedValue ?? photos.first?.id) == photo.id {
                                    Text("Primary")
                                }
                                Menu("Photo actions", systemImage: "ellipsis") {
                                    if let primary { Button("Make primary") { primary.wrappedValue = photo.id } }
                                    Button("Crop") { cropping = photo }
                                    Button("Replace") { open(replacing: photo.id) }
                                    Button("Remove", role: .destructive) {
                                        photos.removeAll { $0.id == photo.id }
                                        if primary?.wrappedValue == photo.id { primary?.wrappedValue = photos.first?.id }
                                    }
                                }.menuStyle(.borderlessButton).fixedSize()
                            }
                        }
                    }
                }.frame(minHeight: 102)
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(targeted ? Color.accentColor.opacity(0.13) : .clear, in: RoundedRectangle(cornerRadius: 6))
        .dropDestination(for: URL.self) { urls, _ in
            importPhotos(urls)
        } isTargeted: { targeted = $0 }
        .sheet(item: $viewing) { FullRecipePhoto(photo: $0) }
        .sheet(item: $cropping) { photo in
            CropRecipePhoto(photo: photo) { updated in
                if let index = photos.firstIndex(where: { $0.id == updated.id }) { photos[index] = updated }
            }
        }
    }

    private func open(replacing id: UUID? = nil) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.jpeg, .png, .heic]
        panel.allowsMultipleSelection = id == nil
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        if panel.runModal() == .OK { _ = importPhotos(panel.urls, replacing: id) }
    }

    @discardableResult
    private func importPhotos(_ urls: [URL], replacing id: UUID? = nil) -> Bool {
        var imported: [RecipePhoto] = []
        for url in urls where url.isFileURL {
            let accessed = url.startAccessingSecurityScopedResource()
            defer { if accessed { url.stopAccessingSecurityScopedResource() } }
            guard let data = try? Data(contentsOf: url), let source = CGImageSourceCreateWithData(data as CFData, nil),
                  let identifier = CGImageSourceGetType(source), let type = UTType(identifier as String),
                  [.jpeg, .png, .heic].contains(where: { type.conforms(to: $0) }),
                  CGImageSourceGetCount(source) > 0 else { continue }
            imported.append(RecipePhoto(image: data))
        }
        if imported.count < urls.count { store.errorMessage = "Some files could not be read as JPG, PNG or HEIC photos." }
        if let id, var replacement = imported.first, let index = photos.firstIndex(where: { $0.id == id }) {
            replacement.id = id
            photos[index] = replacement
        } else {
            photos.append(contentsOf: imported)
        }
        return !imported.isEmpty
    }
}

struct RecipeImage: View {
    var photo: RecipePhoto
    var size: CGFloat

    var body: some View {
        Group {
            if let image = photo.render(maxPixels: max(256, Int(size * 3))) {
                Image(decorative: image, scale: 1).resizable().scaledToFit()
            } else {
                Image(systemName: "photo").foregroundStyle(.secondary)
            }
        }
        .frame(width: size, height: size)
        .background(.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 6))
        .clipShape(RoundedRectangle(cornerRadius: 6))
    }
}

private extension RecipePhoto {
    func render(maxPixels: Int? = nil) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(image as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let w = properties[kCGImagePropertyPixelWidth] as? Int,
              let h = properties[kCGImagePropertyPixelHeight] as? Int else { return nil }
        let longerSide = max(w, h)
        let resolution = min(longerSide, maxPixels ?? longerSide)
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: resolution
        ] as CFDictionary) else { return nil }
        guard let crop else { return cgImage }
        let zoom = min(5, max(1, crop.zoom))
        let width = Double(cgImage.width)
        let height = Double(cgImage.height)
        let rect = CGRect(x: width * (1 - 1 / zoom) * min(1, max(0, crop.horizontal)),
                          y: height * (1 - 1 / zoom) * min(1, max(0, crop.vertical)),
                          width: width / zoom, height: height / zoom).integral
        return cgImage.cropping(to: rect) ?? cgImage
    }
}

private struct FullRecipePhoto: View {
    @Environment(\.dismiss) private var dismiss
    var photo: RecipePhoto
    @State private var fullSize = false
    @State private var image: CGImage?

    var body: some View {
        VStack {
            HStack {
                Toggle("Actual pixels", isOn: $fullSize).toggleStyle(.button)
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            if let image {
                if fullSize {
                    ScrollView([.horizontal, .vertical]) {
                        Image(decorative: image, scale: 1)
                    }
                } else {
                    Image(decorative: image, scale: 1).resizable().scaledToFit().frame(maxHeight: .infinity)
                }
            } else {
                ContentUnavailableView("Photo unavailable", systemImage: "photo")
            }
        }
        .padding()
        .frame(minWidth: 420, idealWidth: 690, minHeight: 360, idealHeight: 550)
        .task { image = photo.render() }
    }
}

private struct CropRecipePhoto: View {
    @Environment(\.dismiss) private var dismiss
    @State var photo: RecipePhoto
    var save: (RecipePhoto) -> Void

    var body: some View {
        VStack(spacing: 12) {
            RecipeImage(photo: photo, size: 275)
            Slider(value: setting(\.zoom), in: 1...5) { Text("Crop zoom") }
            Slider(value: setting(\.horizontal), in: 0...1) { Text("Horizontal position") }
            Slider(value: setting(\.vertical), in: 0...1) { Text("Vertical position") }
            HStack {
                Button("Reset crop") { photo.crop = nil }
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                Button("Save crop") { save(photo); dismiss() }.buttonStyle(.borderedProminent)
            }
        }.padding(20).frame(width: 400)
    }

    private func setting(_ path: WritableKeyPath<PhotoCrop, Double>) -> Binding<Double> {
        Binding(get: { (photo.crop ?? PhotoCrop())[keyPath: path] },
                set: { value in
                    var crop = photo.crop ?? PhotoCrop()
                    crop[keyPath: path] = value
                    photo.crop = crop
                })
    }
}
