SELECT customer_id,
       sum(amount) AS revenue,
       count(*)    AS orders
FROM orders
WHERE status = 'paid'
GROUP BY customer_id
