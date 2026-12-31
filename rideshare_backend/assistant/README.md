# Ask RideShare: how the chatbot works and how it was trained

The chatbot is our own model. It uses no outside AI service (no OpenAI, Gemini or
Claude) and no internet: it runs inside our Django server.

## 1. What happens when a user writes something

Example: *"rides from Multan to Lahore tomorrow morning"*

1. **Understand** (`brain.py`, the trained model): which of 39 topics is it? Here: `find_rides`.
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
| Help | fare, booking, verification, password, SOS, lost items, reports, safe places, write to our team |

Privacy: "how many people" is only a number; names are never shown. Buttons use the same
API and the same permissions as the screens of the app, so the chatbot cannot do anything
that the user is not allowed to do.

Not possible in the chat: changing the password, uploading the CNIC, adding a vehicle, and
SOS. The chatbot opens the right screen for these.

## 3. The training data

| | |
|---|---|
| File | `data/questions.txt` |
| Sentences | 1,758 |
| Topics | 39 |
| Languages | English, Roman Urdu, Urdu |
| Source | Written for this project with the help of Claude (an AI assistant) |
| From the internet or a ready-made dataset | none |
| Messages of real users | none |

We found it better to write the sentences for this app, because its topics (pickup code,
saved routes, bargaining over the fare) are special. The weakness: people who did not
write the data may ask differently. Therefore every real question is stored in the table
`Question` with the topic and the certainty, and the admin sees which ones were not
understood. These can be added to the file.

## 4. How it is trained

    venv/bin/python manage.py train_assistant

It takes about one minute on a normal laptop. No graphics card and no Google Colab needed.

1. **Text to numbers** (TF-IDF): single words, pairs of words, and groups of 3 and 4
   letters. Letter groups help with spelling mistakes and Roman Urdu ("kiraya", "kraya").
2. **Ideas** (`words.py`): words with one meaning in several languages become one idea,
   for example *fare*, *kiraya* and *کرایہ*. Pairs of ideas are used too.
3. **Classifier**: softmax regression (multinomial logistic regression), trained with
   stochastic gradient descent for 15 rounds. Our own code in plain Python: `common/ml.py`.
4. The result is saved as `data/assistant_model.json` (about 3.9 MB, 13,244 features).

If the model is less than 50 % certain, it does not guess: it shows the most likely topics
to choose from, or offers to write to our team.

## 5. Results

**Cross-validation** (5 parts; every sentence is tested by a model that never saw it):

| | |
|---|---|
| First guess is right | 79.7 % |
| Certain enough to answer | 77.1 % |
| Right when it answers | 90.4 % |

**Exam**: 84 new sentences in `data/exam.txt`, never used for training:
**77 of 84 right (91.7 %)**.

**What the features bring** (same split for all, 2 of 4 parts, first guess):

| Features | Right |
|---|---|
| Words, word pairs, letter groups | 71.7 % |
| + ideas | 74.1 % |
| + ideas, counted double | 74.8 % |
| **+ ideas and pairs of ideas (used)** | **76.1 %** |

**To be honest about these numbers**

- The exam was written by the same authors as the training data, so real users will
  probably get a lower result than 91.7 %.
- An earlier exam was thrown away: we had improved the data after seeing its mistakes,
  so it was no longer fair. Its sentences became training data and a new one was written.
- These numbers are about choosing the topic. Reading places and times is checked by
  the automatic tests, not by these percentages.

## 6. Making it better

1. Look in the admin panel for questions that were not understood.
2. Add them to `data/questions.txt` under the right topic (no names or phone numbers).
3. Run `manage.py train_assistant` and compare the results.
4. Do not copy sentences from `data/exam.txt` into the training data.
5. Run `manage.py test assistant` and restart the server.

A new topic also needs an answer in `answers.py` (`TOPICS`); a test checks that every topic has one.
