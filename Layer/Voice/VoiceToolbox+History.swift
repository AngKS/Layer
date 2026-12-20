import CoreGraphics
import Foundation

extension VoiceToolbox {
    func undo() -> String {
        stepThroughHistory(isUndo: true)
    }

    func redo() -> String {
        stepThroughHistory(isUndo: false)
    }

    private func stepThroughHistory(isUndo: Bool) -> String {
        guard let model else { return gone }
        model.prepareHistoryMove()
        guard let history = model.store.undoManager, isUndo ? history.canUndo : history.canRedo else {
            return failed(isUndo ? "There is nothing to undo." : "There is nothing to redo.")
        }
        let isCorrection = spokenCommand.flatMap(VoiceAgent.correction(in:)) != nil
        if isCorrection, correctionUndo == .alreadyDone { return noted(Self.undoneAlready) }
        guard !isCorrection || (isUndo ? model.store.lastStepIsCommand : model.store.nextRedoIsCommand) else {
            return failed(Self.changedByHand)
        }
        guard !isCorrection || correctionUndo == .allowed else { return failed(Self.notThisScreens) }
        if isUndo { history.undo() } else { history.redo() }
        return done(isUndo ? "Undid the last change." : "Redid the last change.")
    }

    static let changedByHand = "That change was made by hand, not by voice, so a correction leaves it. The Undo and Redo buttons work on it."

    static let undoneAlready = "The last change made for this screen has been undone already, so nothing more is undone."

    static let notThisScreens = "A correction for one screen undoes only the last change made for it, so this one stays. The Undo button works on it."

    func refuseCorrection(notThisScreens: Bool = false) -> String {
        if notThisScreens { return failed(Self.notThisScreens) }
        return failed("There's nothing of the last command's to undo: it changed nothing, or something has been changed by hand since.")
    }
}
