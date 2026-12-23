// Portable build only (portable_defs.py): a trigger control becomes its constant default inside a SynthDef built
// with the mxPortable metadata, because FaustCollision translates constant triggers only (MoogFF reset).
+ Symbol {
	tr { |val = 0, lag|
		^if(UGen.buildSynthDef.notNil and: { UGen.buildSynthDef.metadata[\mxPortable] == true }) { val } {
			NamedControl.tr(this, val, lag)
		}
	}
}
