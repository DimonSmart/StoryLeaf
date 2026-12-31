import unittest
import json
from pathlib import Path
from check_inputs import load_reference, speaker_for_stem
from run_experiment import align, completion, metrics, progress, words, token_word_times


class SpeechLabTests(unittest.TestCase):
    def test_exact_book_fixture(self):
        manifest, text, _ = load_reference()
        self.assertEqual(len(words(text)), manifest['display_word_count'])

    def test_speaker_names(self):
        self.assertEqual(speaker_for_stem('Mike-01-natural'), speaker_for_stem('Mike-02-natural'))
        self.assertNotEqual(speaker_for_stem('speaker-01-natural'), speaker_for_stem('speaker-02-natural'))
        self.assertIsNone(speaker_for_stem('no-take-number'))

    def test_repeat_skip_and_substitution(self):
        ref = words('one two three four five six')
        hyp = words('one two two three different six')
        ops = align(ref, hyp)
        score = metrics(ref, hyp, ops)
        self.assertEqual(score['match'], 4)
        self.assertEqual(score['candidate_repeat_words'], 1)
        self.assertEqual(score['deletion'], 1)
        self.assertEqual(score['substitution'], 1)
        self.assertEqual(score['last_matching_book_position'], 6)
        self.assertEqual(progress(ops, list(range(len(hyp))), 7)[-1]['credited_words'], 4)

    def test_hyphen_spoken_form(self):
        ref, hyp = words('stove-lids'), words('stove lids')
        self.assertEqual(metrics(ref, hyp, align(ref, hyp))['match'], 1)

    def test_completion_and_quality_are_separate(self):
        _, text, _ = load_reference()
        ref = words(text)
        spoken = ref[:10] + ref[8:10] + ref[10:30] + ['mistake'] + ref[31:80] + ref[81:]
        ops = align(ref, spoken)
        decision = completion(ref, ops)
        self.assertTrue(decision['completed'])
        self.assertEqual(decision['assignment_words_credited'], 143)
        self.assertLess(metrics(ref, spoken, ops)['credited_fraction'], 1.0)

    def test_false_completion_controls(self):
        _, text, _ = load_reference()
        ref = words(text)
        for label, spoken in [('prefix', ref[:130]), ('long skip', ref[:40] + ref[50:]),
                              ('unrelated', ['the', 'a', 'and'] * 80), ('suffix only', ref[-15:]),
                              ('jump to end', ref[:30] + ref[-10:])]:
            with self.subTest(label=label):
                self.assertFalse(completion(ref, align(ref, spoken))['completed'])

    def test_recorded_experiment_acceptance(self):
        _, text, _ = load_reference()
        ref = words(text)
        summary = json.loads((Path(__file__).parent / 'results' / 'first-run.json').read_text(encoding='utf-8'))
        for run in summary['runs']:
            self.assertEqual(len(run['takes']), 2)
            for take in run['takes']:
                with self.subTest(model=run['backend'], recording=take['file']):
                    hyp = words(take['hypothesis_not_gold'])
                    ops = align(ref, hyp)
                    self.assertTrue(completion(ref, ops)['completed'])
                    self.assertEqual(completion(ref, ops)['assignment_words_credited'], 143)
                    self.assertEqual(metrics(ref, hyp, ops), take['book_alignment'])
            for control in run.get('negative_controls', []):
                with self.subTest(control=control['control']):
                    self.assertFalse(completion(ref, align(ref, words(control['hypothesis_not_gold'])))['completed'])

    def test_timestamps_reconstruct(self):
        self.assertEqual(token_word_times('One two.', ['▁One', '▁t', 'wo', '.'], [0.1, 0.2, 0.3, 0.4]), [0.1, 0.3])
        self.assertIsNone(token_word_times('One two.', ['▁One'], [0.1]))


if __name__ == '__main__':
    unittest.main()
