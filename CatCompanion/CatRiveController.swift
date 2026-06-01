import AppKit
import RiveRuntime

@MainActor
final class CatRiveController {
    private let riveViewModel: RiveViewModel
    private var catInstance: RiveDataBindingViewModel.Instance?
    private var pendingStatus: CatStatus = .default
    private var pendingSpeed: Float = 1.0
    private var pendingMouthIndex: Float = 0

    init() {
        let model = try! RiveModel(fileName: "cat", extension: ".riv", in: .main, loadCdn: false)
        riveViewModel = RiveViewModel(
            model,
            stateMachineName: nil,
            fit: .contain,
            alignment: .center,
            autoPlay: true
        )
        bindCatViewModel()
    }

    func makeView() -> RiveView {
        let view = riveViewModel.createRiveView()
        view.wantsLayer = true
        view.layer?.backgroundColor = NSColor.clear.cgColor
        return view
    }

    func apply(status: CatStatus, speed: Float) {
        pendingStatus = status
        pendingSpeed = speed

        guard let catInstance else { return }

        catInstance.enumProperty(fromPath: "status")?.value = status.rawValue
        catInstance.numberProperty(fromPath: "speed")?.value = speed
        catInstance.numberProperty(fromPath: "mouthIndex")?.value = pendingMouthIndex

        // 兼容旧版 Rive 状态机输入：如果文件还没接上 View Model，也尽量驱动同名输入。
        riveViewModel.setInput("speed", value: speed)
        riveViewModel.setInput("mouthIndex", value: pendingMouthIndex)
        switch status {
        case .default:
            riveViewModel.triggerInput("Default")
        case .music:
            riveViewModel.triggerInput("Music")
        case .listen:
            riveViewModel.triggerInput("Listen")
        case .talking:
            riveViewModel.triggerInput("Talking")
        }
    }

    func applyMouthIndex(_ mouthIndex: Int) {
        pendingMouthIndex = Float(mouthIndex)

        guard let catInstance else { return }
        catInstance.numberProperty(fromPath: "mouthIndex")?.value = pendingMouthIndex
        riveViewModel.setInput("mouthIndex", value: pendingMouthIndex)
    }

    private func bindCatViewModel() {
        guard
            let model = riveViewModel.riveModel,
            let viewModel = model.riveFile.viewModelNamed("Cat"),
            let instance = viewModel.createDefaultInstance()
        else {
            NSLog("CatCompanion: Rive ViewModel 'Cat' was not found. Check cat.riv data binding.")
            return
        }

        model.artboard.bind(viewModelInstance: instance)
        model.stateMachine?.bind(viewModelInstance: instance)
        catInstance = instance
        apply(status: pendingStatus, speed: pendingSpeed)
    }
}
