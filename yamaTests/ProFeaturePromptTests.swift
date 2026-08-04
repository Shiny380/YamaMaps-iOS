import Testing
@testable import yama

struct ProFeaturePromptTests {
    @Test func regionPromptUsesRegionSpecificCopy() {
        let prompt = ProFeaturePrompt.region(name: "Alpine")

        #expect(prompt.featureName == "Alpine")
        #expect(prompt.description == "This map region is part of Pro.")
        #expect(prompt.benefit == "Access more map regions.")
    }

    @Test func layerPromptUsesLayerSpecificCopy() {
        let prompt = ProFeaturePrompt.layer(name: "Satellite")

        #expect(prompt.featureName == "Satellite")
        #expect(prompt.description == "This map layer is part of Pro.")
        #expect(prompt.benefit == "Unlock additional map layers.")
    }

}
