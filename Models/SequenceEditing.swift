enum SequenceEditing {
    static func appending(_ step: Action.Step, to steps: [Action.Step]) -> [Action.Step] {
        steps + [step]
    }

    static func removing(at index: Int, from steps: [Action.Step]) -> [Action.Step] {
        guard steps.indices.contains(index), steps.count > 1 else { return steps }
        var result = steps
        result.remove(at: index)
        return result
    }

    static func moving(at index: Int, by offset: Int,
                       in steps: [Action.Step]) -> [Action.Step] {
        let (target, overflow) = index.addingReportingOverflow(offset)
        guard steps.indices.contains(index), !overflow,
              steps.indices.contains(target) else { return steps }
        var result = steps
        let step = result.remove(at: index)
        result.insert(step, at: target)
        return result
    }
}
