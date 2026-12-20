document.getElementById("year").textContent = new Date().getFullYear();

const btn = document.getElementById("menuBtn");
const links = document.getElementById("navLinks");
btn.addEventListener("click", () => links.classList.toggle("open"));
links.addEventListener("click", (e) => {
  if (e.target.tagName === "A") links.classList.remove("open");
});

const page = location.pathname.split("/").pop() || "index.html";
document.querySelectorAll(".links a[data-page]").forEach((a) => {
  if (a.getAttribute("href") === page) a.classList.add("active");
});
