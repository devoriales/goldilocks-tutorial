# Quiz: Lesson 06, The Goldilocks Dashboard

## Question 1

**The Goldilocks dashboard shows a `>` icon next to your CPU request for a Deployment. What does this mean?**

- A. The recommended CPU is greater than your current setting: you are under-provisioned
- B. Your current CPU request is greater than the recommended value: you are over-provisioned
- C. The recommendation is not yet available: the VPA is still collecting data
- D. Your CPU limit is greater than your CPU request: the pod is in Burstable QoS

## Question 2

**You copy the Burstable YAML from the dashboard for a pod that has only been running for 2 hours. The CPU limit shown is `45000m`. Should you use this value?**

- A. Yes: the dashboard always shows production-ready values
- B. No. The `upperBound` is multiplied by `1 + 1/days of history`, about x13 after 2 hours, so it is far above what the pod uses. Set the limit from the `target` instead (this tutorial uses 2 x target)
- C. Yes, but divide by 2 to account for early data uncertainty
- D. No: limits should always equal requests (Guaranteed QoS only)

## Question 3

**What is the difference between the Guaranteed and Burstable YAML snippets the dashboard generates?**

- A. Guaranteed sets both requests and limits to the VPA `target`; Burstable sets requests to `lowerBound` and limits to `upperBound`
- B. Guaranteed uses the VPA's `upperBound` for safety; Burstable uses the `target` for efficiency
- C. They are identical: the QoS class is chosen by the scheduler, not by the YAML
- D. Guaranteed removes all limits; Burstable sets requests equal to limits

## Question 4

**You open the dashboard and its namespace list is empty. The Goldilocks pods are Running. What is most likely wrong?**

- A. The dashboard requires a license key to show namespace data
- B. The dashboard needs a restart after every new VPA
- C. No namespace has been labeled with `goldilocks.fairwinds.com/enabled=true`
- D. The Goldilocks controller is not connected to the VPA

---

## Answers

| Question | Correct Answer | Explanation |
|----------|---------------|-------------|
| 1 | **B** | The `>` icon means your current value is greater than the recommendation: you are over-provisioned. The `<` icon means the opposite (under-provisioned). Both are warnings: over-provisioning reserves capacity nothing uses, and a request below real use lets the scheduler overpack the node and starves the pod when the node is busy. A missing value gets a `!` icon instead. |
| 2 | **B** | The recommender pads the `upperBound` for short history: it multiplies the 95th percentile plus 15% by `1 + 1/days of history`. After 2 hours that is about x13; at 24 hours x2, after a week x1.14. A limit of 45 cores protects nothing. A is wrong for that reason, and C only halves a number that is still many times too high. D is wrong: Burstable is a valid choice. This tutorial's rule for Burstable is request = target, limit = 2 x target (our rule, not a Kubernetes or Goldilocks one). |
| 3 | **A** | Guaranteed sets `requests == limits == VPA target`. Burstable sets `requests = lowerBound` (the 50th percentile plus 15%, lower while history is short) and `limits = upperBound` (the 95th percentile plus 15%, padded for short history), so the pod can use more than its request when the node has room. Kubernetes derives the QoS class from the requests and limits in the pod spec; there is no separate field. |
| 4 | **C** | The dashboard lists only namespaces labeled `goldilocks.fairwinds.com/enabled=true` (unless it runs in on-by-default mode, Lesson 08). With no labeled namespace the controller has created no VPA objects and the list is empty. The fix is to label a namespace: `kubectl label namespace <name> goldilocks.fairwinds.com/enabled=true`. |
