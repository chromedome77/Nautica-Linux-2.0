extension MathTutor {
    public enum Study {
        case current,answer
        case worksheet(MathLesson,[String])
        case graph([String],[Plot],GraphView)
    }
}

extension MathTutor.Reply {
    /// Only a complete, locally solvable problem may replace the visible inputs.
    public func study() throws -> MathTutor.Study {
        guard status == .math else {return .current}
        if lesson=="current" {return .current}
        if lesson=="graph" || (lesson==nil && formulas?.isEmpty==false) {
            guard let f=formulas,(1...8).contains(f.count),f.allSatisfy({!$0.isEmpty && $0.utf8.count<=300 && !$0.contains(where:\.isNewline)}) else {
                throw FormulaError("Check the number and length of the formulas.")
            }
            let plots=try Plot.read(f).map{try $0.get()}
            guard Set(plots.map(\.dimension).filter{$0>0}).count==1 else {throw FormulaError("Use one graph dimension at a time.")}
            var view=GraphView()
            if let x {
                guard x.count==2,x.allSatisfy({abs($0)<=1e9}),x[1]-x[0]>1e-6,x[1]-x[0]<1e9 else {
                    throw FormulaError("Check the horizontal limits.")
                }
                view.x=(x[0]+x[1])/2;view.reach=(x[1]-x[0])/2
            }
            return .graph(f,plots,view)
        }
        if lesson==nil || lesson=="answer" {return .answer}
        guard let item=MathLesson.allCases.first(where:{String(describing:$0)==lesson}),let inputs,
              inputs.allSatisfy({!$0.contains(where:{$0.isNewline || ($0.asciiValue ?? 32)<32})}) else {
            throw FormulaError("I couldn’t match the worksheet and its inputs.")
        }
        _=try item.evaluate(inputs)
        return .worksheet(item,inputs)
    }
}

extension MathTutor {
    /// Keep unambiguous calculator notation local. Leave prose and word problems to the tutor.
    public func studyQuestion(_ question:String)->Reply? {
        var text=question.lowercased().split(whereSeparator:\.isWhitespace).joined(separator:" ")
        if text.last=="?" {text.removeLast()}
        func remove(_ starts:[String])->Bool {
            guard let prefix=starts.first(where:text.hasPrefix) else {return false}
            text=String(text.dropFirst(prefix.count));return true
        }
        func sheet(_ lesson:MathLesson,_ values:[String])->Reply? {
            guard let work=try? lesson.evaluate(values) else {return nil}
            return Reply(.math,work.title+"  ·  "+work.result,lesson:String(describing:lesson),inputs:values)
        }
        _=remove(["please ","can you ","what is the ","what is ","find the "])
        if remove(["derivative of ","slope of ","tangent to "]) {
            let parts=text.split(separator:" at ")
            guard parts.count==2 else {return nil}
            text=String(parts[1]).filter{!$0.isWhitespace}
            _=remove(["x="])
            return sheet(.tangent,[String(parts[0]),text])
        }
        if remove(["integral of ","integrate "]) {
            let parts=text.split(separator:" from ")
            guard parts.count==2 else {return nil}
            let bounds=parts[1].split(separator:" to ")
            guard bounds.count==2 else {return nil}
            return sheet(.integral,[String(parts[0]),bounds.joined(separator:","),"80"])
        }
        let plot=remove(["graph ","plot ","draw "])
        let solve = !plot && remove(["solve for x: ","solve for x ","solve ","roots of ","zeros of "])
        if !plot {
            let sides=text.split(separator:"=",omittingEmptySubsequences:false)
            if sides.count==2 || (solve && sides.count==1),
               let lhs=try? Formula(String(sides[0])).polynomial,
               let rhs=try? Formula(sides.count==2 ? String(sides[1]):"0").polynomial {
                let p=lhs-rhs
                func n(_ v:Double)->String {Formula.text(v,digits:15)}
                if p.z != 0 {return sheet(.quadratic,[n(p.z),n(p.y),n(p.x)])}
                if p.y != 0 {return sheet(.line,[n(p.y),n(lhs.x),n(rhs.x)])}
                return nil
            }
        }
        guard !solve,text.utf8.count<=300,let p=try? Plot(text),p.dimension>0,
              plot || text.contains("=") || (p.constant==nil && text.contains("x")) else {return nil}
        return Reply(.math,"Plotted "+text,formulas:[text],lesson:"graph")
    }
}

private extension Formula {
    /// Coefficients of 1, x and x². Never infer a polynomial by sampling an arbitrary function.
    var polynomial:SIMD3<Double>? {
        typealias P=SIMD3<Double>
        var stack=[P]()
        for op in code {
            switch op {
            case .number(let n):stack.append(P(n,0,0))
            case .variable(0):stack.append(P(0,1,0))
            case .neg:stack.append(-stack.removeLast())
            case .add,.sub,.mul,.div,.pow:
                let b=stack.removeLast(),a=stack.removeLast()
                switch op {
                case .add:stack.append(a+b)
                case .sub:stack.append(a-b)
                case .mul:
                    guard (a.z==0 || b.y==0 && b.z==0),(b.z==0 || a.y==0) else {return nil}
                    stack.append(P(a.x*b.x,a.x*b.y+a.y*b.x,a.x*b.z+a.y*b.y+a.z*b.x))
                case .div where b.y==0 && b.z==0 && b.x != 0:stack.append(a/b.x)
                case .pow where b==P(2,0,0) && a.z==0:stack.append(P(a.x*a.x,2*a.x*a.y,a.y*a.y))
                default:return nil
                }
            default:return nil
            }
        }
        return stack.last
    }
}
