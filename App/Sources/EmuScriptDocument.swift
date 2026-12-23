//
//  EmuScriptDocument.swift
//  EmuScript
//
//  Copyright (c) 2026 Sylvain Pearson - Licensed under the MIT license
//  Source code repository: https://github.com/sylvain-pearson/EMU-Script
//

import SwiftUI
import UniformTypeIdentifiers

// The type of document
extension UTType { static var emuscript: UTType { UTType(importedAs: "spearson.emuscript") } }


// -----------------------------------------------------------------------------------------
// The lists of instruments and playlist items. It is made global, so the user's selection
// is retained when the document is reloaded
// -----------------------------------------------------------------------------------------
class Global {
    static var instruments: [MusicalInstrument] = [ ]
    static var playlist: [PlaylistItem] = [ ]
}

// ----------------------------------------------------------------
// The clickable area of a note on the staff
// ----------------------------------------------------------------
struct NotePosition {
    var x: Int
    var y: Int
    var width: Int
    var height: Int
    var step : Step
}

// ------------------------------------------------------------------------
// An EmuScript document is a musical composition loaded from a text file
// ------------------------------------------------------------------------
final public class EmuScriptDocument: FileDocument  {
    
    var text: String
    var parser : ScriptParser
    var instruments: [MusicalInstrument] = []
    var playlist: [PlaylistItem] = []
    var sequences: [String : String] = [:]
    var midiNotes: [String : MidiNote] = [:]
    var ccNumbers: [String : Int] = [:]
    var strumOrArps: [String : StrumOrArp]  = [:]
    var chords = Chords()
    var reloadCounter = 0
    var composition: MusicalComposition
    var measuresCount = 8
    var positions : [NotePosition] = []
    var properties : Properties = Properties()
    
    static public var readableContentTypes: [UTType] { [.emuscript] }
    
    // -------------------------------
    // Thw default class initializer
    // -------------------------------
    init() {
        self.composition = MusicalComposition()
        self.parser = ScriptParser()
        self.text = """
        [composition]
        title: "Untitled"
        by: "Someone"
        time: 4/4
        BPM: 120
        transposition: 0
        playlist: intro

        [instruments]
        synth: "MIDI Input", channel=1, octave=3, velocity=80

        [intro]
        synth: C D E F | G A B C'
        """
        
        loadDocument()
    }
    
    // ----------------------------------------------------------------------
    // The class initializer: loads an EMU-Script document from a text file
    // ----------------------------------------------------------------------
    public init(configuration: ReadConfiguration) throws {
        
        guard let data = configuration.file.regularFileContents,
              let fileContent = String(data: data, encoding: .utf8)
        else {
            throw CocoaError(.fileReadCorruptFile)
        }

        self.text = fileContent
        self.composition = MusicalComposition()
        self.instruments = []
        self.playlist = []
        self.sequences = [:]
        self.midiNotes = [:]
        self.ccNumbers = [:]
        self.strumOrArps = [:]
        self.measuresCount = 0
        self.parser = ScriptParser()
        loadDocument()
    }

    // ----------------------------------------------------------------------------------------
    // This function is called when the user has selected or unselected a musical instrument
    // ----------------------------------------------------------------------------------------
    public func onInstrumentSelection(id: UUID, isSelected : Bool, isMuted : Bool) {
        for i in 0..<instruments.count {
            if (instruments[i].id == id) {
                instruments[i].isSelected = isSelected
                instruments[i].isMuted = isMuted
                Global.instruments = instruments
                break
            }
        }
    }
    
    // ----------------------------------------------------------------------------------------
    // This function is called when the user has selected or unselected a playlist item
    // ----------------------------------------------------------------------------------------
    public func onPlaylistSelection(id: UUID, isSelected : Bool) {
        for i in 0..<playlist.count {
            if (playlist[i].id == id) {
                playlist[i].isSelected = isSelected
                Global.playlist = playlist
                break
            }
        }
    }
   
    // -------------------------------------------------------------
    // Get the main octave of the instrument as a MIDI value (0-7)
    // -------------------------------------------------------------
    func getInstrumentOctave(name: String) -> UInt8 {
        var octave: UInt8 = 0
        for instrument in instruments {
            if (instrument.name == name) {
                octave = instrument.octave
            }
        }
        if (octave == 0) {  // drum
            return 0
        }
        else {
            return octave + 2
        }
    }
    
    // -------------------------------------------------------------
    // Get the velocity of the instrument as a MIDI value (0-127)
    // -------------------------------------------------------------
    func getInstrumentVelocity(name: String) -> UInt8 {
        var velocity: UInt8 = 0
        for instrument in instruments {
            if (instrument.name == name) {
                velocity = instrument.velocity
            }
        }
        return velocity
    }

    // --------------------------------------------------------------
    // Get the count of measures to be displayed in the music sheet
    // --------------------------------------------------------------
    func getSelectedMeasuresCount() -> Int {
        var count = 0
        for i in 0..<playlist.count {
            if (playlist[i].isSelected) {
                count += composition.getSectionLength(name: playlist[i].name)
            }
        }
        return count
    }
    
    // -----------------------------------------------------------------
    // Get the count of instruments to be displayed in the music sheet
    // -----------------------------------------------------------------
    func getSelectedInstrumentsCount() -> Int {
        var count = 0
        for i in 0..<instruments.count {
            if (instruments[i].isSelected) {
                count += 1
            }
        }
        return count
    }
    
    // -----------------------------------------
    // Verify if an instrument name is defined
    // -----------------------------------------
    func isAnInstrument(name: String) -> Bool {
        var result = false
        if (name == "chord" || name == "text") {
            result = true
        }
        else {
            for instrument in instruments {
                if (instrument.name == name) {
                    result = true
                }
            }
        }
        return result
    }
    
    // ---------------------------
    // Check if a track is muted
    // ---------------------------
    func isTrackMuted(_ trackId: Int) -> Bool {
        var result = false        
        for  instrument in instruments {
            if (instrument.isMuted && instrument.trackId == trackId) {
                result = true
                break
            }
        }
        return result
    }
    
    // -------------------------------------------
    // Get a CC number specific to an instrument
    // -------------------------------------------
    func getCC(_ ccName: String, instrumentName: String) -> Int {
        var ccNumber = 0
        let key = instrumentName + "." + ccName
        
        if (ccNumbers.keys.contains(key)) {
            ccNumber = ccNumbers[key]!
        }
        else {
            let key = "all." + ccName
            if (ccNumbers.keys.contains(key)) {
                ccNumber = ccNumbers[key]!
            }
        }

        return ccNumber
    }
    
    // -------------------------------------------------
    // Load all sections of the text document (script)
    // -------------------------------------------------
    func loadDocument()
    {
        self.composition = MusicalComposition()
        self.instruments = []
        self.playlist = []
        self.ccNumbers = [:]
        self.measuresCount = 0

        self.parser.parse(self.text)
        
        loadCompositionSection()
        loadInstrumentsSection()
        loadSequencesSection()
        loadSoundsSection()

        let sectionNames = Set(playlist.map { $0.name })
        for sectionName in sectionNames {
            loadMusicalSection(name: sectionName)
        }
        
        loadCCSection()
        loadControlSection()
        
        measuresCount = 0
        for item in playlist {
            for section in composition.sections {
                if (item.name == section.name) {
                    measuresCount = measuresCount + section.getLength()
                }
            }
        }
           
        // Restore the previous selection of instruments, if any
        for i in 0..<instruments.count {
            if (i < Global.instruments.count && instruments[i].name == Global.instruments[i].name) {
                instruments[i].isSelected = Global.instruments[i].isSelected
                instruments[i].isMuted = Global.instruments[i].isMuted
            }
        }
        // Restore the previous selection of playlist items, if any
        for i in 0..<playlist.count {
            if (i < Global.playlist.count && playlist[i].name == Global.playlist[i].name) {
                playlist[i].isSelected = Global.playlist[i].isSelected
            }
        }
        
        self.properties = composition.getProperties()

        reloadCounter += 1
    }
        
    // ------------------------------------
    // Load the [composition) section
    // ------------------------------------
    func loadCompositionSection()  {
           
        let sectionName = "composition"
        if let section = parser.getSection(name: sectionName)
        {
            for line in section.textLines
            {
                let key = line.key.lowercased()
                
                if (key == "playlist") {
                    self.composition.playlist = []
                    for keyword in line.getValues(separator: ",") {
                        let itemName = String(keyword).trimmingCharacters(in: .whitespaces)
                        self.playlist.append(PlaylistItem(name: itemName))
                        self.composition.playlist.append(itemName)
                    }
                }
                else if (key == "bpm") {
                    if let n = toNumber(line.value, min: 30, max: 180, name: "BPM", line: line.lineNumber) {
                        self.composition.BPM = UInt8(n)
                    }
                }
                else if (key == "time") {
                    let timeSignature = line.value
                    if (!self.composition.setTimeSignature(timeSignature)) {
                        parser.error(.unsupportedTimeSignature, info: timeSignature, at: line.lineNumber)
                    }
                }
                else if (key == "transposition") {
                    let transposition = toNumber(line.value)
                    if (transposition >= -7 && transposition <= 7) {
                        self.composition.transposition = Int8(transposition)
                    } else {
                        parser.error(.invalidTransposition, info: line.value, at: line.lineNumber)
                    }
                }
                else if (key == "title") {
                    self.composition.name = line.value.trimmingCharacters(in: ["\""])
                }
                else if (key == "by") {
                    self.composition.autor = line.value.trimmingCharacters(in: ["\""])
                }
                /*
                else if (key == "cc") {
                    self.ccNumbers.merge(parseCCList(line)) { (x, y) in x }
                }
                 */
                else if (key != "info") {
                    parser.error(.unexpectedKeyword, info: line.key, at: line.lineNumber)
                }
            }
        }
        else {
            parser.error(.missingSection, info: sectionName)
        }
    }
    
    // -----------------------------------------
    // Load the [instruments] section
    // -----------------------------------------
    func loadInstrumentsSection()  {

        let sectionName = "instruments"
        var trackId = 100
        
        if let section = parser.getSection(name: sectionName)
        {
            for line in section.textLines
            {
                var instrument = MusicalInstrument(name: line.key, trackId: trackId)
                trackId += 1

                for keyValue in line.getValues(separator: ",")
                {
                    let array = keyValue.split(separator: "=")
                    if (array.count == 2)
                    {
                        let key = String(array[0]).trimmingCharacters(in: .whitespaces)
                        let value = String(array[1]).trimmingCharacters(in: .whitespaces)
                        
                        if (key == "channel") {
                            if let n = toNumber(value, min: 1, max: 16, name: "channel", line: line.lineNumber) {
                                instrument.channel = UInt8(n - 1)
                            }
                        }
                        else if (key == "octave") {
                            if let n = toNumber(value, min: 1, max: 4, name: "octave", line: line.lineNumber) {
                                instrument.octave = UInt8(n)
                            }
                        }
                        else if (key == "velocity") {
                            if let n = to7bitsNumber(value, name: "velocity", line: line.lineNumber) {
                                instrument.velocity = UInt8(n)
                            }
                        }
                        else if (key != "info") {
                            parser.error(.unexpectedKeyword, info: key, at: line.lineNumber)
                        }
                    }
                    else if (array.count == 1) {
                        instrument.endpoint = String(array[0]).trimmingCharacters(in: .punctuationCharacters)
                    }
                    else {
                        parser.error(.syntaxError, info: keyValue, at: line.lineNumber)
                    }
                }
                
                instruments.append(instrument)
            }
        }
        else {
            parser.error(.missingSection, info: sectionName)
        }

    }
    
    // -----------------------------------------
    // Load the optional [sequences] section
    // -----------------------------------------
    func loadSequencesSection()  {
        sequences = [:]
        if let section = parser.getSection(name: "sequences") {
            for line in section.textLines {
                if let sequence = sequences[line.key] {
                    sequences[line.key] = sequence + " | " + line.value
                }
                else {
                    sequences[line.key] = line.value
                }
            }
        }
    }
        
    // -------------------------------------------
    // Load the optional [sounds] section
    // -------------------------------------------
    func loadSoundsSection()
    {
        let sectionName = "sounds"
        
        if let section = parser.getSection(name: sectionName)
        {
            for line in section.textLines
            {
                let soundName = line.key
                let functionText = ""
                var step = 6
                var duration = 6
                var msec = 10
                var vdec = 3
                
                var functionName = ""
                var firstArg = ""
                if (line.value.contains("(") && line.value.hasSuffix(")") ) {
                    var args = parser.parseFunction(text: line.value)
                    if (args.count > 1) {
                        functionName = args.removeFirst()
                        firstArg = args.removeFirst()
                        line.value = ""
                        for arg in args {
                            if (!line.value.isEmpty) {
                                line.value += ", "
                            }
                            line.value += arg
                        }
                    }
                }

                for keyValue in parser.splitComaSeparatedList(line.value) {
                    
                    let array = keyValue.split(separator: "=")
                    if (array.count == 2)
                    {
                        let key = String(array[0]).trimmingCharacters(in: .whitespaces)
                        let value = String(array[1]).trimmingCharacters(in: .whitespaces)
                        
                        if (key == "duration") {
                            if let n = toNumber(value, min: 2, max: 24, name: "duration", line: line.lineNumber) {
                                duration = n
                            }
                        }
                        else if (key == "msec") {
                            if let n = toNumber(value, min: 3, max: 15, name: "msec", line: line.lineNumber) {
                                msec = n
                            }
                        }
                        else if (key == "vdec") {
                            if let n = toNumber(value, min: 0, max: 10, name: "vdec", line: line.lineNumber) {
                                vdec = n
                            }
                        }
                        else if (key == "step") {
                            if let n = toNumber(value, min: 2, max: 24, name: "step", line: line.lineNumber) {
                                step = n
                            }
                        }
                        else {
                            parser.error(.unexpectedKeyword, info: key, at: line.lineNumber)
                        }
                    }
                    else {
                        parser.error(.syntaxError, info: keyValue, at: line.lineNumber)
                    }
                }
                               
                if (functionName != "" && firstArg != "") {

                    if (functionName == "midi") {
                        var midiNote = MidiNote(name: soundName)
                        if let n = toNumber(firstArg, min: 0, max: 127, name: "MIDI", line: line.lineNumber) {
                            midiNote.value = n
                        }
                        midiNotes[soundName] = midiNote
                    }
                    else if (functionName == "arp" || functionName == "strum") {
                        var sequence = [UInt8]()
                        for c in firstArg {
                            if let n = toNumber(String(c), min: 1, max: 6, name: functionName, line: line.lineNumber) {
                                sequence.append(UInt8(n))
                            }
                        }
                        if (functionName == "arp") {
                            let arp = StrumOrArp(sequence: sequence, step: UInt8(step), duration: UInt8(duration))
                            strumOrArps[soundName] = arp
                        }
                        else if (functionName == "strum") {
                            let strum = StrumOrArp(sequence: sequence, msec: UInt8(msec), vdec: UInt8(vdec))
                            strumOrArps[soundName] = strum
                        }
                    }
                    else {
                        parser.error(.unexpectedKeyword, info: functionName, at: line.lineNumber)
                    }
                }
                else {
                    parser.error(.syntaxError, info: functionText, at: line.lineNumber)
                }
            }
        }
    }
    
    // -------------------------------------------
    // Load the optional [CC] section
    // -------------------------------------------
    func loadCCSection() {
        let sectionName = "CC"
        
        if let section = parser.getSection(name: sectionName)
        {
            for line in section.textLines {
                let instrumentName = line.key
                let map = parseCCList(line)
                
                if (isAnInstrument(name: instrumentName) == false && instrumentName != "all"){
                    parser.error(.undefinedInstrument, info: instrumentName, at: line.lineNumber)
                }
                else {
                    for cc in map {
                        let key = instrumentName + "." + cc.key
                        self.ccNumbers[key] = cc.value
                    }
                }
            }
        }
    }
    
    // -------------------------------------------
    // Load the optional [control] section
    // -------------------------------------------
    func loadControlSection()
    {
        let sectionName = "control"
        
        if let section = parser.getSection(name: sectionName)
        {
            for line in section.textLines {
                
                let target = line.getPath()
                
                var instrumentName = ""
                if (target.count > 0) {
                    instrumentName = String(target[0])
                    if (!isAnInstrument(name: instrumentName)) {
                        parser.error(.undefinedInstrument, info: instrumentName, at: line.lineNumber)
                        break
                    }
                }
                
                var sectionName = (composition.sections.count > 0) ? composition.sections[0].name : ""
                if (target.count > 1) {
                    sectionName = String(target[1])
                    if (!composition.isASection(name: sectionName)) {
                        parser.error(.undefinedSection, info: instrumentName, at: line.lineNumber)
                        break
                    }
                }
                
                let measures = composition.getSection(name: sectionName).getMeasures(instrumentName: instrumentName)
                
                var measureStart : Float = 0
                if (target.count > 2) {
                    if let n = toFloat(target[2], min: 1, max: 99, name: "measure", line: line.lineNumber) {
                        measureStart = n
                    }
                }
                
                var functionName = ""
                var ccName = ""
                if (line.value.contains("(") && line.value.hasSuffix(")") ) {
                    var args = parser.parseFunction(text: line.value)
                    if (args.count > 1) {
                        functionName = args.removeFirst()
                        ccName = args.removeFirst()
                        line.value = ""
                        for arg in args {
                            if (!line.value.isEmpty) {
                                line.value += ", "
                            }
                            line.value += arg
                        }
                    }
                }
                
                if (functionName == "change") {
                    processControlFunction(measures: measures, measureNumber: measureStart, ccName: ccName,
                                           line: line, instrumentName: instrumentName)
                }
                else {
                    processControlLine(measures: measures, measureNumber: measureStart,
                                       line: line, instrumentName: instrumentName)
                }
            }
        }
    }
    
    // ------------------------------------------------------------------------------
    // Add the velocity changes, program changes and/or CC to the requested mesures
    // ------------------------------------------------------------------------------
    func processControlLine(measures: [Measure], measureNumber: Float, line: TextLine, instrumentName: String) {
        
        var pos = 0
        var doneOnce = false
        let start = Int((measureNumber-1) * Float(composition.stepsPerBeat * composition.beatsPerMeasure))
       
        var map : [String:String] = [:]
        map = parseKeyValueList(line)
        
        for measure in measures {
            for step in measure.steps {
                if (pos >= start) {
                    for cc in map {
                        if (cc.key == "velocity") {
                            // Set tyhe velocity till the end of the musical section
                            let velocity = to7bitsNumber(cc.value, name: cc.key, line: line.lineNumber) ?? 0
                            step.velocity = velocity
                        }
                        else if (!doneOnce) {
                            // Set the CC once at the specified position
                            if (cc.key == "program") {
                                var programId = parseProgramId(cc.value, lineNumber: line.lineNumber)
                                var bankId = UInt8(programId / 128)
                                programId = programId - (UInt16(bankId) * 128)
                                if (map.keys.contains("bank")) {
                                    bankId += parseBankId(map["bank"]!, lineNumber: line.lineNumber)
                                }
                                step.ccMessages.append(MidiControl(bank: bankId, program: UInt8(programId)))
                            }
                            else if (cc.key == "bank") {
                                // parsed whith program
                            }
                            else {
                                let messageId = getCC(cc.key, instrumentName: instrumentName)
                                let ccValue = to7bitsNumber(cc.value, name: cc.key, line: line.lineNumber) ?? 0
                                if (messageId == 0) {
                                    parser.error(.unexpectedKeyword, info: cc.key, at: line.lineNumber)
                                }
                                else {
                                    step.ccMessages.append(MidiControl(id: UInt8(messageId), value: UInt8(ccValue)))
                                }
                            }
                        }
                    }
                    doneOnce = true
                }
                pos += step.length
            }
        }
    }
    
    // ---------------------------------------------------------------------------------------
    // Increase or decrease progressively the velocity or a specific CC over a period of time
    // ---------------------------------------------------------------------------------------
    func processControlFunction(measures: [Measure], measureNumber: Float, ccName: String, line: TextLine, instrumentName: String)  {
        
        var measureStart = measureNumber
        var measureEnd : Float = 0
        var map : [String:String] = [:]
        map = parseKeyValueList(line)
        
        if (measureStart == 0) {
            // If no start is specified, start at the first measure.
            measureStart = 1
        }
        
        if (!map.keys.contains("span")) {
            // If no span is specified: end at the last measure of the section.
            measureEnd = Float(measures.count + 1)
        }
        else {
            let duration = toFloat(map["span"]! , min: 1, max: 99, name: "span", line: line.lineNumber) ?? 0
            measureEnd = Float(measureStart) + duration
        }
        
        let fromValue = to7bitsNumber(map["from"] ?? "0", name: ccName, line: line.lineNumber) ?? 0
        let toValue = to7bitsNumber(map["to"] ?? "127", name: ccName, line: line.lineNumber) ?? 0
        let curveType = toNumber(map["curve"] ?? "0" , min: -2, max: 2, name: "curve", line: line.lineNumber) ?? 0
        
        let duration = Int((measureEnd - measureStart) * Float(composition.stepsPerBeat * composition.beatsPerMeasure))
        let start = Int((measureStart-1) * Float(composition.stepsPerBeat * composition.beatsPerMeasure))
        let curve = Curve(startValue: fromValue, endValue: toValue, duration: duration, type: curveType)
        
        var pos = 0
     
        if (ccName == "velocity") {
            for measure in measures {
                for step in measure.steps {
                    if (pos >= start) {
                        step.velocity = curve.getValue(at: pos - start)
                    }
                    pos += step.length
                }
            }
        }
        else {
            var isDone = false
            for measure in measures {
                for step in measure.steps {
                    if (pos >= start) {
                        let messageId = getCC(ccName, instrumentName: instrumentName)
                        if (messageId != 0) {
                            step.ccMessages.append(MidiControl(id: UInt8(messageId), curve: curve))
                        }
                        else  {
                            parser.error(.unexpectedKeyword, info: ccName, at: line.lineNumber)
                        }
                        isDone = true
                        break
                    }
                    else {
                        pos += step.length
                    }
                }
                if (isDone) {
                    break
                }
            }
        }
    }
        
    // ------------------------------------------
    // Load a musical section
    // -----------------------------------------
    func loadMusicalSection(name: String)
    {
        let sectionName = name

        if let section = parser.getSection(name: sectionName)
        {
            // Make sure the chords are processed first
            section.moveLineFirst(key: "chord")
            
            loadMusicalSection(name: name, section: section)
        }
        else {
            parser.error(.undefinedSection, info: sectionName, at: parser.getLineNumber(sectionName: "composition", lineKey: "playlist"))
        }
    }
    
    // ----------------------------------
    // Parse and load a musical section
    // ----------------------------------
    func loadMusicalSection(name: String, section: ScriptSection) {

        let musicalSection = MusicalSection(name: name, length: 4)
        var measureNumbers : [String : Int] = [:]

        let prepocessor = Preprocessor(self)
        
        for line in prepocessor.preProcess(section.textLines) {
               
            let instrumentName = line.key
            let text = line.value

            var measures: [Measure]  = []
            var measureNumber = 0
            
            if let n = measureNumbers[line.key] {
                measureNumber = n
            }
            
            if (!isAnInstrument(name: instrumentName)) {
                parser.error(.undefinedInstrument, info: instrumentName, at: line.lineNumber)
                break
            }
            
            let phrases = text.split(separator: "|")
            let octave = getInstrumentOctave(name: instrumentName)
            
            for phrase in phrases {
                let measure = Measure()
                var measureStepsLength = 0

                measureNumber += 1
                let tokens = parser.tokenise(String(phrase))
                var defaultStepLength = getMeasureStepLength(tokens)
                   
                for word in tokens {
                    if (word == "-") {
                        if (measure.steps.count > 0) {
                            let lastStep = measure.steps.last!
                            lastStep.length += defaultStepLength
                            measureStepsLength += defaultStepLength
                        }
                        else if (measures.count > 0 || musicalSection.measures[instrumentName] != nil) {
                            // A sustained note from the previous measure
                            let lastStep = (measures.count > 0) ? measures.last!.steps.last! :
                                            musicalSection.measures[instrumentName]!.last!.steps.last!
                            lastStep.sustain = true
                            
                            let step = lastStep.clone()
                            step.length = defaultStepLength
                            step.sustained = true
                            step.sustain = false
                            measure.steps.append(step)
                            measureStepsLength += step.length
                        }
                    }
                    else if (word == ")") {
                        defaultStepLength *= 2
                    }
                    else if (word == "(") {
                        defaultStepLength /= 2
                    }
                    else if (word == "]") {
                        defaultStepLength *= 3
                    }
                    else if (word == "[") {
                        defaultStepLength /= 3
                    }
                    else {
                        let chord = musicalSection.getChordAt(measureNumber: measureNumber, position: measureStepsLength)
                        let step = parseStep(text: String(word), octave: octave, instrumentName: instrumentName, chord: chord, length: defaultStepLength)
                        measure.steps.append(step)
                        measureStepsLength += step.length
                        
                        if (step.isError()) {
                            parser.error(step.error, info: step.text, at: line.lineNumber)
                        }
                    }
                }
                
                let stepsPerMeasure = composition.stepsPerBeat * composition.beatsPerMeasure
                if (measureStepsLength < stepsPerMeasure) {
                    // Add a silence to fill the gap
                    let silence = Step(transposition: composition.transposition)
                    silence.length = stepsPerMeasure - measureStepsLength
                    measure.steps.append(silence)
                }
                
                if (tokens.count > 0)
                {
                    measures.append(measure)
                }
            }
      
            measureNumbers[line.key] = measureNumber
            
            if (musicalSection.measures[instrumentName] == nil) {
                musicalSection.measures[instrumentName] = measures
            }
            else {
                musicalSection.measures[instrumentName]!.append(contentsOf: measures)
            }
        }
        
        composition.sections.append(musicalSection)
    }

    // ---------------------------
    // Get measure step length
    // ---------------------------
    func getMeasureStepLength(_ tokens : [String]) -> Int {
        var timeCount : Double = 0.0
        var timeUnit : Double = 1.0
        
        for token in tokens {
            if (token == "(") {
                timeUnit /= 2.0
            }
            else if (token == ")") {
                timeUnit *= 2.0
            }
            else if (token == "[") {
                timeUnit /= 3.0
            }
            else if (token == "]") {
                timeUnit *= 3.0
            }
            else if (token.hasSuffix("-") && token.count > 1) {
                timeCount += (timeUnit * 1.5)
            }
            else {
                timeCount += timeUnit
            }
        }

        if (Int(timeCount) > 0) {
            let result = Double(composition.stepsPerBeat * composition.beatsPerMeasure) / timeCount
            return Int(result)
        }
        else {
            return 0
        }
    }
    
    // --------------------------------------------------
    // Parse a musical step, such as "123", "-" or "4"
    // --------------------------------------------------
    func parseStep(text: String, octave: UInt8, instrumentName: String, chord: String, length: Int) -> Step {
        let step = Step(transposition: composition.transposition)
        var notes = text
        
        step.length = length
        step.velocity = Int(getInstrumentVelocity(name: instrumentName))
    
        if (notes.hasSuffix("-")) {
            // dotted note
            notes = String(notes.dropLast())
            step.length += length/2
        }
        
        let isText = instrumentName.contains("text")
        let isChord = instrumentName.contains("chord")
        let isDrum = (octave == 0 && !isText && !isChord)
        
        for note in parser.tokeniseChord(notes) {

            if (midiNotes[note] != nil && (isDrum || note.count > 1 || note <= "A" || note >= "G")) {
                // We do not allow override of notes A to G
                if let midiNote = midiNotes[note] {
                    step.add(midiNote: midiNote.value, text: midiNote.name, isDrum: isDrum)
                }
            }
            else if let strumOrArp = strumOrArps[note] {
                step.playing = strumOrArp
            }
            else if (isDrum) {
                for c in note {
                    let note = String(c)
                    if let midiNote = midiNotes[note] {
                        step.add(midiNote: midiNote.value, text: midiNote.name, isDrum: isDrum)
                    }
                    else {
                        step.add(drum: note)
                    }
                }
            }
            else if (isText) {
                step.add(text: note)
            }
            else if (isChord) {
                step.add(text: note)
                if (chords.get(note) == "" && note != ".") {
                    step.error = .invalidChord
                }
            }
            else {
                var stepNotes = ""
                if (note == "chord") {
                    stepNotes = chords.get(chord)
                }
                else if (note.starts(with: "chord(") && note.hasSuffix(")")) {
                    let args = parser.parseFunction(text: note)
                    let n = (args.count == 2) ? toNumber(args[1]) : 0
                    if (n > 0) {
                        stepNotes = chords.get(chord, notesCount: n)
                    }
                    else {
                        step.error = .syntaxError
                    }
                }
                else if (note == "root") {
                    stepNotes = chords.getChordRoot(chord)
                }
                else if (note == "bass") {
                    stepNotes = chords.getChordBass(chord)
                }
                else {
                    stepNotes = chords.get(note)
                }
                if (stepNotes == "") {
                    stepNotes = note
                }
                
                step.add(notes: stepNotes, octave: octave)
            }
        }
        
        if (!isText) {
            step.text = notes
        }
        
        return step
    }
    
    // ------------------------------------------------
    // Parse a coma separated list of CC name=value
    // ------------------------------------------------
    func parseCCList(_ line: TextLine) -> [String : Int] {
        var result: [String : Int] = [:]
        
        for phrase in line.value.split(separator: ",") {
            let expression = phrase.split(separator: "=")
            if (expression.count == 2) {
                let ccName = String(expression[0]).trimmingCharacters(in: .whitespaces)
                if let ccValue = to7bitsNumber(String(expression[1]), name: "CC", line: line.lineNumber) {
                    result[ccName] = ccValue
                }
            }
            else {
                parser.error(.keyValueError, info: "", at: line.lineNumber)
            }
        }
        
        return result
    }
   
    // ------------------------------------------------
    // Parse a coma separated key=value list
    // ------------------------------------------------
    func parseKeyValueList(_ line: TextLine) -> [String : String] {
        var result: [String : String] = [:]
        
        for phrase in line.value.split(separator: ",") {
            let expression = phrase.split(separator: "=")
            if (expression.count == 2) {
                let key = String(expression[0]).trimmingCharacters(in: .whitespaces)
                let value = String(expression[1]).trimmingCharacters(in: .whitespaces)
                result[key] = value
            }
            else {
                parser.error(.keyValueError, info: "", at: line.lineNumber)
            }
        }
        
        return result
    }
    
    // -----------------------------------
    // Parse a bank identifier
    // -----------------------------------
    func parseBankId(_ text: String, lineNumber: UInt16) -> UInt8 {
        var bankId: UInt8 = 0

        if (text.count == 1 && text.first! >= "A" && text.first! <= "H") {
            // A-H bank identifier
            bankId = UInt8(text.first!.asciiValue! - Character("A").asciiValue!)
        }
        else if (text.count > 0 && text.first! == "0") {
            // Zero based bank identifier
            let n = toNumber(text, min: 0, max: 255, name: "bank", line: lineNumber) ?? 0
            bankId = UInt8(n)
        }
        else {
            // One based bank identifier
            let n = toNumber(text, min: 1, max: 256, name: "bank", line: lineNumber) ?? 1
            bankId = UInt8(n - 1)
        }

        return bankId
    }
    
    // -----------------------------------
    // Parse a program identifier
    // -----------------------------------
    func parseProgramId(_ text: String, lineNumber: UInt16) -> UInt16 {
        var programId : UInt16 = 0

        if (text.count > 1 && text.first! >= "A" && text.first! <= "F") {
            // Elektron program identifier: from A1 to F16
            var id = text
            let group = UInt16(id.removeFirst().asciiValue! - Character("A").asciiValue!)
            let n = toNumber(id, min: 1, max: 16, name: "program", line: lineNumber) ?? 1
            programId = (group * 16) + UInt16(n - 1)
        }
        else if (text.count > 0 && text.first! == "0") {
            // Zero based program identifier
            let n = toNumber(text, min: 0, max: 999, name: "program", line: lineNumber) ?? 0
            programId = UInt16(n)
        }
        else  {
            // One based program identifier
            let n = toNumber(text, min: 1, max: 128, name: "program", line: lineNumber) ?? 1
            programId = UInt16(n - 1)
        }

        return programId
    }

    // ------------------------------
    // Convert a string to a number
    // ------------------------------
    func toNumber(_ text: String) -> Int {
        var result : Int = 0
        let num = Int(text)
        if (num != nil) {
            result = num!
        }

        return result
    }
    
    // --------------------------------------------------
    // Convert a string to a float with error checking
    // --------------------------------------------------
    func toFloat(_ text: String, min: Int, max: Int, name: String, line: UInt16) -> Float? {
        var result : Float? = nil
        
        if let num = Float(text) {
            if (num < Float(min) || num > Float(max)) {
                let info = String(localized: "Invalid \(name) number: '\(text)'; must be between \(min) and \(max))")
                parser.error(.error, info: info, at: line)
            }
            else {
                result = num
            }
        }
        else {
            let info = String(localized: "Invalid \(name) number: '\(text)'.")
            parser.error(.error, info: info, at: line)
        }

        return result
    }
    
    // --------------------------------------------------
    // Convert a string to a number with error checking
    // --------------------------------------------------
    func toNumber(_ text: String, min: Int, max: Int, name: String, line: UInt16) -> Int? {
        var result : Int? = nil
        
        if let num = Int(text) {
            if (num < min || num > max) {
                let info = String(localized: "Invalid \(name) number: '\(text)'; must be between \(min) and \(max))")
                parser.error(.error, info: info, at: line)
            }
            else {
                result = num
            }
        }
        else {
            let info = String(localized: "Invalid \(name) number: '\(text)'.")
            parser.error(.error, info: info, at: line)
        }

        return result
    }
    
    // ----------------------------------------
    // Convert a string to a CC Value (0-127)
    // ----------------------------------------
    func to7bitsNumber(_ text: String, name: String, line: UInt16) -> Int? {
        var result : Int? = nil
        
        if (text.hasSuffix("%")) {
            if let num = Int(text.prefix(text.count-1)) {
                if (num >= 0 && num <= 100) {
                    result = ((Int)(num * 127)) / 100
                }
                else {
                    parser.error(.invalidPercent, info: text, at: line)
                }
            }
        }
        else {
            result = toNumber(text, min: 0, max: 127, name: name, line: line)
        }
        
        return result
    }
    
    // -----------------------------------------------
    // A method required by the FileDocument protocol
    // -----------------------------------------------
    public func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        loadDocument()
        let data = self.text.data(using: .utf8)
        return .init(regularFileWithContents: data!)
    }
}
