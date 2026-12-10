# Quiz: Lesson 04, Installing Goldilocks

## Question 1

**What are the two components that Goldilocks installs?**

- A. A scraper and an alertmanager
- B. A controller and a dashboard
- C. A recommender and an updater
- D. An admission controller and a scheduler

## Question 2

**What happens immediately after you install Goldilocks but before labeling any namespace?**

- A. Goldilocks automatically labels all namespaces in the cluster
- B. The dashboard shows an error: "VPA not found"
- C. Nothing: the controller waits for namespaces labeled `goldilocks.fairwinds.com/enabled=true`
- D. Goldilocks creates VPA objects for every namespace in the cluster

## Question 3

**Your Goldilocks pod shows `ImagePullBackOff`. The describe output shows it is trying to pull `quay.io/fairwinds/goldilocks:v4.16.5`. What is the fix?**

- A. The v4.16.5 image does not exist anywhere; downgrade to v4.14.0
- B. Add `imagePullPolicy: Never` to avoid pulling from registries
- C. Fairwinds moved the image in v4.15.0 and `quay.io` has no v4.15 or later tags. Set `image.repository` to `us-docker.pkg.dev/fairwinds-ops/oss/goldilocks` (the chart's default) in your values
- D. Create an ImagePullSecret for the quay.io registry

## Question 4

**The lesson's values file sets `vpa.enabled: false` and `metrics-server.enabled: false`. What do these two lines do?**

- A. They tell Goldilocks it can work without the VPA and metrics-server
- B. They keep the chart's bundled VPA and metrics-server sub-charts off, which is already the chart's default, so the cluster keeps the one VPA and metrics-server installed in steps 1 and 2
- C. They delay the VPA and metrics-server until after Goldilocks is installed
- D. They stop the Goldilocks dashboard from reading VPA objects and node metrics

---

## Answers

| Question | Correct Answer | Explanation |
|----------|---------------|-------------|
| 1 | **B** | Goldilocks installs two Deployments: the **controller**, which watches for labeled namespaces and manages VPA objects, and the **dashboard**, a web UI that reads VPA recommendations and shows them. The VPA recommender and updater are separate VPA components, installed in step 2. |
| 2 | **C** | The Goldilocks controller uses a namespace label (`goldilocks.fairwinds.com/enabled=true`) as its trigger. Until at least one namespace carries it, the controller creates nothing and the dashboard lists no namespaces. Goldilocks is opt-in per namespace unless you turn on on-by-default mode (Lesson 08). |
| 3 | **C** | Goldilocks v4.15.0 moved its image from `quay.io/fairwinds/goldilocks` to `us-docker.pkg.dev/fairwinds-ops/oss/goldilocks`, and no v4.15 or later tag was ever pushed to `quay.io`. A is wrong: v4.16.5 exists, in the new registry. B is wrong: with `Never` the kubelet only uses an image already on the node, and this one is not there. D is wrong: a pull secret cannot fetch a tag that does not exist. |
| 4 | **B** | The Goldilocks chart includes optional sub-charts for the VPA and metrics-server. Both are off by default; setting them to `false` makes that visible in the values file. Turned on, `vpa.enabled` would install Fairwinds' VPA chart (VPA 1.7.1) next to the VPA 1.8.1 from step 2. A is wrong: Goldilocks needs both, it only does not install them. C is wrong: the order is metrics-server, then the VPA, then Goldilocks, and these flags do not change it. D is wrong: the dashboard reads VPA objects whoever installed the VPA. |
