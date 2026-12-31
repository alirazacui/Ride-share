# Ask RideShare: how the chatbot works and how it was trained

The chatbot is our own model. It uses no outside AI service (no OpenAI, Gemini or
Claude) and no internet: it runs inside our Django server.

## 1. What happens when a user writes something

Example: *"rides from Multan to Lahore tomorrow morning"*

1. **Understand** (`brain.py`, the trained model): which of 47 topics is it? Here: `find_rides`.
2. **Read the details** (`slots.py`, `ride_request.py`, fixed rules, not trained):
   from = Multan, to = Lahore, tomorrow, morning. Also cheap, AC, women, seats.
3. **Look it up** (`live.py`): the answer comes from the real database at that moment.
4. **Offer a button** (`actions.py`) when something can be done. Nothing happens before
   the user taps it, and important steps ask "are you sure?" first.

The model only chooses the topic. It never invents an answer: every sentence is
written by us or filled with real numbers from the database.

Follow-ups work for 10 minutes: "and tomorrow?" continues the last question about rides
or people.

## 2. What it can do

| Kind | Examples |
|---|---|
| Live answers | rides to a place, rides on my saved routes, how many people travel now, next ride, passengers, payments, earnings, spending, rating, vehicles, statistics, notifications, last report |
| Actions | create a ride, cancel, accept or reject a passenger, agree on a fare, show the pickup code, confirm a payment, give stars, write to the driver or passengers, start and finish a ride, share a ride with the family, change the language |
| Help | fare, booking, verification, password, SOS, lost items, reports, safe places, app problems, women's rides, luggage and pets, late drivers, changing a booking, privacy, repeated rides, about the app, write to our team |

Privacy: "how many people" is only a number; names are never shown. Buttons use the same
API and the same permissions as the screens of the app, so the chatbot cannot do anything
that the user is not allowed to do.

Not possible in the chat: changing the password, uploading the CNIC, adding a vehicle, and
SOS. The chatbot opens the right screen for these.

## 3. The training data

| | |
|---|---|
| File | `data/questions.txt` |
| Sentences | 2,429 (1,758 on 31 Dec morning, 671 added the same evening) |
| Topics | 47 |
| Languages | English, Roman Urdu, Urdu |
| Source | Written for this project with the help of Claude (an AI assistant) |
| Copied from the internet or a ready-made dataset | none; other ride apps were read to see *which* questions people ask (section 7) |
| Messages of real users | none |

We found it better to write the sentences for this app, because its topics (pickup code,
saved routes, bargaining over the fare) are special. The weakness: people who did not
write the data may ask differently. Therefore every real question is stored in the table
`Question` with the topic and the certainty, and the admin sees which ones were not
understood. These can be added to the file.

## 4. How it is trained

    venv/bin/python manage.py train_assistant

It takes about one minute on a normal laptop. No graphics card and no Google Colab needed.

1. **One spelling** (`spelling.py`): *kesy, kese, kaisay* become *kaise*; Hindi letters
   become Roman letters; small typing mistakes (*creat*) become the closest known word;
   and every word gets a code for its sound, so words that sound alike look alike.
2. **Text to numbers** (TF-IDF): single words, pairs of words, and groups of 3 and 4
   letters. Letter groups help with spelling mistakes and Roman Urdu ("kiraya", "kraya").
3. **Ideas** (`words.py`): words with one meaning in several languages become one idea,
   for example *fare*, *kiraya* and *کرایہ*. Pairs of ideas are used too.
4. **Classifier**: softmax regression (multinomial logistic regression), trained with
   stochastic gradient descent for 15 rounds. Our own code in plain Python: `common/ml.py`.
5. The result is saved as `data/assistant_model.json` (about 6 MB).

If the model is less than 50 % certain, it does not guess: it shows the most likely topics
to choose from, or offers to write to our team.

## 5. Results

**Cross-validation** (5 parts; every sentence is tested by a model that never saw it):

| | |
|---|---|
| First guess is right | 77.2 % |
| Certain enough to answer | 76.6 % |
| Right when it answers | 88.3 % |

Before, with 39 topics, it was 79.7 %, 77.1 % and 90.4 %. More topics make the choice harder.

**Exam** (`data/exam.txt`, 84 new sentences, quite clean spelling): **79 of 84** (before: 77).

**Messy exam** (`data/exam_messy.txt`, 126 sentences as people really type: *"mjy dr lg rha
ha"*, *"boking cancl krni ha"*, Hindi letters). It was written before the new training
sentences and is never trained on.

| | Answered correctly | Wrong answer | Says it is not sure |
|---|---|---|---|
| Before (103 sentences of the 39 old topics) | 56.3 % | 7 | 38 |
| Only the spelling step added, same training data | 90.3 % | 4 | 6 |
| With new sentences and 8 new topics (all 126) | 90.5 % | 5 | 7 |

**What the features bring** (same split for all, 2 of 4 parts, first guess):

| Features | Right |
|---|---|
| Words, word pairs, letter groups | 71.7 % |
| + ideas | 74.1 % |
| + ideas, counted double | 74.8 % |
| **+ ideas and pairs of ideas (used)** | **76.1 %** |

**To be honest about these numbers**

- Both exams were written by the same authors as the training data and the spelling
  rules, so real users will probably get lower results.
- An earlier exam was thrown away: we had improved the data after seeing its mistakes,
  so it was no longer fair. Its sentences became training data and a new one was written.
- These numbers are about choosing the topic. Reading places and times is checked by
  the automatic tests, not by these percentages.

## 6. Making it better

1. In the admin panel, open Support → "Teach the assistant". Choose what each question meant.
   Do not use questions with names or phone numbers.
2. Or write new ones in `data/questions.txt` under the right topic.
3. Run `manage.py train_assistant` and compare the results.
4. Do not copy sentences from the two exams into the training data.
5. Run `manage.py test assistant` and restart the server.

A new topic also needs an answer in `answers.py` (`TOPICS`); a test checks that every topic has one.

## 7. What we learned from other people

* Spelling: A. R. Khan et al., *A Clustering Framework for Lexical Normalization of Roman
  Urdu*, <https://arxiv.org/abs/2004.00088>. Idea used: a sound code for Roman Urdu.
  Our code is simpler and is not their UrduPhone program.
* Training data: Rasa, *10 Best Practices for Designing NLU Training Data*,
  <https://rasa.com/blog/10-best-practices-for-designing-nlu-training-data>. Used: real spelling
  mistakes in the data, letter groups, topics that do not overlap, an off-topic group, no
  sentences made by a template.
* Oracle, *DOs and DON'Ts for Conversational Design*,
  <https://docs.oracle.com/en-us/iaas/digital-assistant/doc/intents-dos-donts.html>. Used: a similar
  number of sentences per topic, and test sentences kept apart.
* Which questions people ask: the help pages of inDrive (<https://indrive.com/en-pk/help/passengers>)
  and the terms of BlaBlaCar. Only the themes were used, no text was copied.
* Not used: the datasets MASSIVE and Bitext. They are about other subjects, and we found no
  Roman Urdu dataset for ride sharing.
